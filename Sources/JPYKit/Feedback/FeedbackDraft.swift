import Foundation

enum FeedbackKind: String, Codable, CaseIterable, Identifiable {
    case bug, idea, other

    var id: Self { self }

    var title: String {
        switch self {
        case .bug: "Bug"
        case .idea: "Idea"
        case .other: "Other"
        }
    }

    var prompt: String {
        switch self {
        case .bug: "What did you do, and what happened instead?"
        case .idea: "What would you like to do, and when would you use it?"
        case .other: "Anything you want to say."
        }
    }

    /// The form of the same name in .github/ISSUE_TEMPLATE.
    var form: String { "\(rawValue).yml" }
}

/// What somebody wrote and has not sent yet.
struct FeedbackDraft: Codable, Equatable {
    var kind = FeedbackKind.bug
    var text = ""
    var addsDetails = true
    /// Names of files beside the draft, in the order they were added.
    var files: [String] = []
    /// Where it was opened to be sent. Only the person knows whether it was.
    var handedTo: Channel?
    /// Added, but not copied yet when jpy quit. Only for the next time, never part of what is sent. nil in drafts from before.
    var unfinished: [Unfinished]?

    struct Unfinished: Codable, Equatable {
        /// Its place among the pictures and videos.
        var index: Int
        var original: URL
    }

    enum Channel: String, Codable { case gitHub, email }

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty && unfinished == nil }
}

/// The draft and its files, in one folder that is gone once it was sent.
struct FeedbackStore {
    var folder: URL = NoteStore.defaultDirectory.appending(path: "feedback")

    private var file: JSONFile<FeedbackDraft> { JSONFile(url: folder.appending(path: "draft.json")) }

    func load() -> FeedbackDraft {
        let hasDraft = FileManager.default.fileExists(atPath: file.url.path)
        guard var draft = file.load() else {
            // Sending the next one clears this folder, so one that cannot be read leaves with its pictures.
            if hasDraft { try? FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: "feedback-unreadable-\(UUID().uuidString)")) }
            return FeedbackDraft()
        }
        draft.files.removeAll { !FileManager.default.fileExists(atPath: url($0).path) }
        return draft
    }

    func save(_ draft: FeedbackDraft) throws { try file.save(draft) }

    func clear() { try? FileManager.default.removeItem(at: folder) }

    func url(_ name: String) -> URL { folder.appending(path: name) }

    /// Halves of what was being made when jpy quit.
    func removeLeftovers(besides files: [String]) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where [FeedbackMedia.Kind.picture, .video].contains(where: { name.hasPrefix("\($0.rawValue)-") }) && !files.contains(name) {
            try? FileManager.default.removeItem(at: url(name))
        }
    }

    /// A plain name, because the one a file came with can say more than its picture.
    func newName(_ kind: FeedbackMedia.Kind, _ type: String) -> String {
        (1...).lazy.map { "\(kind.rawValue)-\($0).\(type)" }.first { name in
            let stem = (name as NSString).deletingPathExtension
            return !((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { ($0 as NSString).deletingPathExtension == stem }
        }!
    }
}
