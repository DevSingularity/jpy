import Foundation

/// Notes, scripts, the shelf and the clipboard history live here, so closing this one folder to other accounts covers them all.
enum AppFolder {
    static func makePrivate(_ folder: URL = NoteStore.defaultDirectory) {
        let owner: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: owner)
        // Creating it changes nothing when it is already there.
        try? FileManager.default.setAttributes(owner, ofItemAtPath: folder.path)
    }
}
