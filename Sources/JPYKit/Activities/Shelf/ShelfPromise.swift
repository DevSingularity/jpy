import AppKit

/// A file another app writes only once it is dropped. Photos and Mail drag these.
protocol ShelfPromise {
    /// Returns how many times `done` will run, once per file, on any thread.
    func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int
}

struct PasteboardPromise: ShelfPromise {
    let receiver: NSFilePromiseReceiver

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static let types = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func all(on pasteboard: NSPasteboard) -> [any ShelfPromise] {
        let found = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
        return (found ?? []).map(PasteboardPromise.init)
    }

    func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int {
        receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.queue) { url, error in
            done(error.map { .failure($0) } ?? .success(url))
        }
        return max(1, receiver.fileNames.count)
    }
}
