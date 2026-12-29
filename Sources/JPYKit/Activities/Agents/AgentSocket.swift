import Darwin
import Foundation

/// Listens on a Unix socket that only this user can reach. All of it runs on one queue.
final class AgentSocket: @unchecked Sendable {
    enum Reply: Equatable, Sendable {
        case noted, hold(Int), allow, deny

        var line: String {
            switch self {
            case .noted: "ok\n"
            case .hold(let seconds): "hold \(seconds)\n"
            case .allow: "allow\n"
            case .deny: "deny\n"
            }
        }
    }

    struct Limits {
        var message = 4 * 1024 * 1024
        var connections = 32
        /// To send the whole message, and again for the app to react to it.
        var seconds = 2.0
    }

    private final class Connection {
        let id: Int
        let file: Int32
        let source: DispatchSourceRead
        var buffer = Data()
        var header: Header?
        var isDelivered = false
        var isHeld = false
        var deadline: DispatchWorkItem?

        init(id: Int, file: Int32, queue: DispatchQueue) {
            self.id = id
            self.file = file
            source = DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)
            source.setCancelHandler { Darwin.close(file) }
        }
    }

    struct Header: Equatable {
        static let maximum = 400
        var tool: AgentTool
        var length: Int
        var iTermSession: String?
        var bundle: String?

        init?(_ line: Data, limit: Int) {
            let words = String(decoding: line, as: UTF8.self).split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard words.count == 5, words[0] == "jpy1", let tool = AgentTool(rawValue: words[1]),
                  let length = Int(words[2]), length > 0, length <= limit else { return nil }
            self.tool = tool
            self.length = length
            iTermSession = words[3] == "-" ? nil : words[3]
            bundle = words[4] == "-" ? nil : words[4]
        }
    }

    private let path: String
    private let limits: Limits
    private let received: @Sendable (AgentEvent, Int) -> Void
    /// The hook has gone. True when it was still waiting, false when it never learned that jpy would answer.
    private let left: @Sendable (Int, Bool) -> Void
    private let queue = DispatchQueue(label: "jpy.agents.socket", qos: .userInitiated)
    private var listener: DispatchSourceRead?
    private var connections: [Int: Connection] = [:]
    private var nextID = 1

    init(path: String, limits: Limits = Limits(), received: @escaping @Sendable (AgentEvent, Int) -> Void, left: @escaping @Sendable (Int, Bool) -> Void) {
        self.path = path
        self.limits = limits
        self.received = received
        self.left = left
    }

    /// The folder must already be private.
    func start() throws { try queue.sync { try listen() } }

    func stop() {
        queue.sync {
            guard let listener else { return }
            self.listener = nil
            listener.cancel()
            unlink(path)
            connections.values.forEach { $0.deadline?.cancel(); $0.source.cancel() }
            connections = [:]
        }
    }

    /// Everything but a hold is the last word on a connection.
    func reply(_ reply: Reply?, to id: Int) {
        queue.async { [self] in
            guard let connection = connections[id] else {
                if case .hold = reply { left(id, false) }
                return
            }
            connection.deadline?.cancel()
            if let reply {
                let line = Array(reply.line.utf8)
                _ = Darwin.write(connection.file, line, line.count)
                if case .hold = reply { return connection.isHeld = true }
            }
            close(connection)
        }
    }

    private func listen() throws {
        guard listener == nil else { return }
        var address = try Self.address(path)
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid() else { throw POSIXError(.EEXIST) }
            // Another copy of jpy may be running. Only a socket nobody answers is left over.
            guard !Self.isAnswered(address) else { throw POSIXError(.EADDRINUSE) }
            unlink(path)
        }
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        guard file >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        // Nobody can connect before listen, so the mode is right by then.
        guard Self.with(&address, { bind(file, $0, $1) }) == 0, chmod(path, 0o600) == 0,
              Self.prepare(file), Darwin.listen(file, 16) == 0 else {
            let error = POSIXError(.init(rawValue: errno) ?? .EIO)
            Darwin.close(file)
            throw error
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(on: file) }
        source.setCancelHandler { Darwin.close(file) }
        listener = source
        source.resume()
    }

    private func accept(on listening: Int32) {
        while true {
            let file = Darwin.accept(listening, nil, nil)
            guard file >= 0 else { return }
            var user = uid_t.max, group = gid_t.max
            guard connections.count < limits.connections, Self.prepare(file),
                  getpeereid(file, &user, &group) == 0, user == getuid() else {
                Darwin.close(file)
                continue
            }
            let connection = Connection(id: nextID, file: file, queue: queue)
            nextID += 1
            connections[connection.id] = connection
            connection.source.setEventHandler { [weak self, weak connection] in
                if let connection { self?.read(connection) }
            }
            connection.source.resume()
            limitTime(of: connection)
        }
    }

    private func limitTime(of connection: Connection) {
        connection.deadline?.cancel()
        let work = DispatchWorkItem { [weak self, weak connection] in
            if let connection { self?.close(connection) }
        }
        connection.deadline = work
        queue.asyncAfter(deadline: .now() + limits.seconds, execute: work)
    }

    private func read(_ connection: Connection) {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = Darwin.read(connection.file, &chunk, chunk.count)
            if count < 0, errno == EAGAIN || errno == EINTR { return }
            guard count > 0, !connection.isDelivered else {
                close(connection)
                if connection.isHeld { left(connection.id, true) }
                return
            }
            connection.buffer.append(contentsOf: chunk[..<count])
            guard take(connection) else { return close(connection) }
        }
    }

    /// False when the message breaks the rules.
    private func take(_ connection: Connection) -> Bool {
        if connection.header == nil {
            guard let end = connection.buffer.prefix(Header.maximum).firstIndex(of: 0x0A) else { return connection.buffer.count < Header.maximum }
            guard let header = Header(Data(connection.buffer[..<end]), limit: limits.message) else { return false }
            connection.header = header
            connection.buffer = Data(connection.buffer[(end + 1)...])
        }
        guard let header = connection.header, connection.buffer.count <= header.length else { return false }
        guard connection.buffer.count == header.length else { return true }
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        getsockopt(connection.file, SOL_LOCAL, LOCAL_PEERPID, &pid, &size)
        let host = AgentHost.caller(pid, iTermSession: header.iTermSession, bundle: header.bundle)
        guard let event = AgentEvent(tool: header.tool, json: connection.buffer, host: host) else { return false }
        connection.buffer = Data()
        connection.isDelivered = true
        limitTime(of: connection)
        received(event, connection.id)
        return true
    }

    private func close(_ connection: Connection) {
        guard connections.removeValue(forKey: connection.id) != nil else { return }
        connection.deadline?.cancel()
        connection.source.cancel()
    }

    private static func prepare(_ file: Int32) -> Bool {
        var on: Int32 = 1
        return fcntl(file, F_SETFL, O_NONBLOCK) == 0 && fcntl(file, F_SETFD, FD_CLOEXEC) == 0
            && setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
    }

    private static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    private static func with(_ address: inout sockaddr_un, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { call($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    private static func isAnswered(_ address: sockaddr_un) -> Bool {
        var address = address
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { Darwin.close(file) }
        return with(&address) { connect(file, $0, $1) } == 0
    }
}
