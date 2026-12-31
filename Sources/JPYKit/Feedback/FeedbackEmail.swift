import AppKit

/// A draft in the person's own mail app, for people without a GitHub account.
enum FeedbackEmail {
    /// Not decided. While it is empty, the panel does not offer email.
    static let address = ""

    @MainActor static func compose(to address: String, subject: String, text: String, files: [URL]) -> Bool {
        guard let service = NSSharingService(named: .composeEmail) else { return false }
        (service.recipients, service.subject) = ([address], subject)
        let items = [text] as [Any] + files
        guard service.canPerform(withItems: items) else { return false }
        service.perform(withItems: items)
        return true
    }
}
