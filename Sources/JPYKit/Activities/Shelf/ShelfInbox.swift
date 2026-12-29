import Foundation

/// Lets another component put a file it made on the shelf without knowing the shelf.
enum ShelfInbox {
    static let name = Notification.Name("jpy.shelf.receive")

    static func send(_ data: Data, named fileName: String, through center: NotificationCenter = .default) {
        center.post(name: name, object: nil, userInfo: ["data": data, "name": fileName])
    }

    static func read(_ note: Notification) -> (data: Data, name: String)? {
        guard let data = note.userInfo?["data"] as? Data, let name = note.userInfo?["name"] as? String else { return nil }
        return (data, name)
    }
}
