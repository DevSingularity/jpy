import Foundation

/// The login that GitHub's own command line tool keeps on this Mac. jpy asks for it, holds it in memory and saves it nowhere.
struct GitHubCLI: Sendable {
    /// Never carries what the tool printed, so a login cannot reach the screen or a log.
    enum Failure: Error, Equatable {
        case notInstalled, noLogin, tooOld, noAnswer

        var text: String {
            switch self {
            case .notInstalled: "GitHub CLI is no longer on this Mac. Install it again, or use a token."
            case .noLogin: "GitHub CLI has no login for github.com. Run gh auth login in Terminal."
            case .tooOld: "Your GitHub CLI is too old for this. Update it to version 2.103 or newer."
            case .noAnswer: "GitHub CLI did not give an answer jpy can use."
            }
        }
    }

    /// Homebrew, GitHub's own installer and MacPorts. An app opened from Finder does not know where a shell looks.
    var places = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh"].map { URL(filePath: $0) }
    var timeout: TimeInterval = 10

    private static let queue = DispatchQueue(label: "jpy.github-cli", qos: .userInitiated)

    private var program: URL? { places.first { FileManager.default.isExecutableFile(atPath: $0.path) } }
    var isInstalled: Bool { program != nil }

    func token() async throws -> String {
        guard let program else { throw Failure.notInstalled }
        return try await withCheckedThrowingContinuation { done in
            Self.queue.async { done.resume(with: Result { try ask(program) }) }
        }
    }

    private func ask(_ program: URL) throws -> String {
        let process = Process(), output = Pipe(), errors = Pipe(), ended = DispatchSemaphore(value: 0)
        process.executableURL = program
        // Without a host it could hand out the login for a company's own server. Without a refresh it can be stopped at any time.
        process.arguments = ["auth", "token", "--hostname", "github.com", "--no-refresh"]
        process.environment = ProcessInfo.processInfo.environment.filter { $0.key != "GH_DEBUG" && $0.key != "DEBUG" }
            .merging(["GH_TELEMETRY": "false", "GH_NO_UPDATE_NOTIFIER": "1", "GH_PROMPT_DISABLED": "1"]) { $1 }
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, output, errors)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { throw Failure.noAnswer }
        guard ended.wait(timeout: .now() + timeout) == .success else {
            kill(process.processIdentifier, SIGKILL)
            throw Failure.noAnswer
        }
        guard process.terminationStatus == 0 else {
            throw Self.start(of: errors).contains("unknown flag") ? Failure.tooOld : .noLogin
        }
        let token = Self.start(of: output).trimmingCharacters(in: .whitespacesAndNewlines)
        // It goes into a header, so nothing but one plain word.
        guard !token.isEmpty, token.count < Self.limit / 2, token.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else { throw Failure.noAnswer }
        return token
    }

    private static let limit = 4096

    /// Only what is there already. Something the tool started could hold the other end open for ever.
    private static func start(of pipe: Pipe) -> String {
        let file = pipe.fileHandleForReading.fileDescriptor
        var bytes = [UInt8](repeating: 0, count: limit)
        guard fcntl(file, F_SETFL, O_NONBLOCK) != -1 else { return "" }
        let count = read(file, &bytes, limit)
        return String(decoding: bytes.prefix(max(0, count)), as: UTF8.self)
    }
}
