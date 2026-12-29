import Darwin
import Foundation

/// Hands out complete lines from one buffer. Used by one thread at a time.
///
/// Files are read, not mapped: a tool may shorten a log at any time, and a mapped page that is gone ends the app.
final class AgentLineReader: @unchecked Sendable {
    let parser = AgentLogParser()
    /// No message is this long. Such a line is skipped, so memory has a limit.
    static let longestLine = 64 << 20

    private static let size = 1 << 20
    private var buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
    private var capacity = size

    deinit { buffer.deallocate() }

    /// Moves `offset` behind the last complete line. False when the end could not be reached.
    func read(_ handle: FileHandle, from offset: inout UInt64, to end: UInt64, line: (Data) -> Void) throws -> Bool {
        defer { if capacity > Self.size { resize(to: Self.size, keeping: 0) } }
        var cursor = offset, held = 0, isSkipping = false
        while cursor < end {
            if Task.isCancelled { return false }
            if held == capacity {
                if capacity < Self.longestLine { resize(to: capacity * 2, keeping: held) } else { (held, isSkipping) = (0, true) }
            }
            let count = pread(handle.fileDescriptor, buffer + held, min(capacity - held, Int(end - cursor)), off_t(cursor))
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
            guard count > 0 else { return false }
            cursor += UInt64(count)
            let filled = held + count
            var start = 0, search = held
            autoreleasepool {
                while let found = memchr(buffer + search, 0x0A, filled - search) {
                    let newline = buffer.distance(to: found)
                    if !isSkipping, newline > start { line(Data(bytesNoCopy: buffer + start, count: newline - start, deallocator: .none)) }
                    isSkipping = false
                    (start, search) = (newline + 1, newline + 1)
                }
            }
            held = isSkipping ? 0 : filled - start
            if start > 0 {
                offset = cursor - UInt64(filled - start)
                memmove(buffer, buffer + start, held)
            }
        }
        return true
    }

    private func resize(to size: Int, keeping count: Int) {
        let new = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        memcpy(new, buffer, count)
        buffer.deallocate()
        (buffer, capacity) = (new, size)
    }
}
