import SwiftUI

/// What stood in an open sheet when jpy quit. It has a file of its own, so what was saved before stays as it is until somebody presses Save.
struct SheetDrafts<Value: Codable & Equatable & Identifiable> where Value.ID: Equatable {
    struct Draft: Codable {
        var value: Value
        var isNew: Bool
    }

    static var limit: Int { 20 }
    let file: JSONFile<[Draft]>

    init(url: URL) { file = JSONFile(url: url) }

    private var all: [Draft] { file.load() ?? [] }

    /// The latest one. A new sheet has no other name to go by, so any new draft fits it.
    func draft(for value: Value, isNew: Bool) -> Value? {
        all.last { $0.isNew == isNew && (isNew || $0.value.id == value.id) && $0.value != value }?.value
    }

    func keep(_ value: Value, isNew: Bool) {
        try? file.save((all.filter { $0.value.id != value.id } + [Draft(value: value, isNew: isNew)]).suffix(Self.limit))
    }

    func discard(_ id: Value.ID) {
        let before = all, left = before.filter { $0.value.id != id }
        guard left.count < before.count else { return }
        if left.isEmpty { try? FileManager.default.removeItem(at: file.url) } else { try? file.save(left) }
    }
}

private struct DraftKeeper<Value: Codable & Equatable & Identifiable>: ViewModifier where Value.ID: Equatable {
    @Binding var value: Value
    let isNew: Bool
    let drafts: SheetDrafts<Value>?
    let quitting: Notification.Name
    let summary: (Value) -> String
    @State private var opened: Value?
    @State private var offer: Value?

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if let offer {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Not saved when jpy quit")
                        Text(summary(offer)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("Delete draft", role: .destructive) {
                        drafts?.discard(offer.id)
                        self.offer = nil
                    }
                    Button("Use draft") {
                        value = offer
                        self.offer = nil
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            content
        }
        .onAppear {
            guard opened == nil else { return }
            opened = value
            offer = drafts?.draft(for: value, isNew: isNew)
        }
        .onReceive(NotificationCenter.default.publisher(for: quitting)) { _ in
            if let opened, value != opened { drafts?.keep(value, isNew: isNew) }
        }
    }
}

extension View {
    /// Keeps what stands in a sheet when jpy quits, and offers it when the sheet opens again.
    func keepsDraft<Value: Codable & Equatable & Identifiable>(
        of value: Binding<Value>, isNew: Bool, in drafts: SheetDrafts<Value>?, quitting: Notification.Name = NSApplication.willTerminateNotification,
        summary: @escaping (Value) -> String
    ) -> some View where Value.ID: Equatable {
        modifier(DraftKeeper(value: value, isNew: isNew, drafts: drafts, quitting: quitting, summary: summary))
    }
}
