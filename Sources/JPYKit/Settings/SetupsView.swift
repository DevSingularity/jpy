import SwiftUI
import UniformTypeIdentifiers

struct SetupsView: View {
    let preferences: Preferences
    let navigation: SettingsNavigation
    @State private var name = ""
    @State private var renaming: Setup?
    @State private var newName = ""
    @State private var exported: SetupDocument?
    @State private var isImporting = false
    @State private var review: SetupReview?
    @State private var problem: String?

    private var values: PreferenceValues { preferences.values }
    private var isFull: Bool { values.setups.count >= Setup.limit }

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Name", text: $name, prompt: Text("Work, Recording, Travel")).onSubmit(save)
                    Button("Save", action: save).disabled(isFull || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: { Text("Save what you have now") } footer: {
                SectionNote(isFull ? "\(Setup.limit) setups is the most jpy keeps. Delete one first."
                    : "Keeps your pages, header, closed notch and options, and follows what you change while in use.")
            }
            Section {
                ForEach(values.setups, content: row)
                if values.setups.isEmpty { Text("No setups yet").foregroundStyle(.secondary) }
                Button("Import…") { isImporting = true }.disabled(isFull)
            } header: { Text("Your setups") } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if !values.setups.isEmpty { SectionNote("The three dots can let a setup come by itself, with an external display or at set hours. The one before returns after that. A setup you choose in between stays.") }
                    SectionNote("Your own things, such as places and shortcuts, are the same in every setup. Exports leave them out, like tokens, notes, commands, copies and device names. To take everything to another Mac, use Back up in General.")
                }
            }
        }
        .formStyle(.grouped)
        .alert("Rename setup", isPresented: isPresent($renaming), presenting: renaming) { setup in
            TextField("Name", text: $newName)
            Button("Rename") { preferences.values.renameSetup(setup.id, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Could not use this file", isPresented: isPresent($problem), presenting: problem) { _ in } message: { Text($0) }
        .fileExporter(isPresented: isPresent($exported), document: exported, contentType: SetupFile.type, defaultFilename: exported?.fileName) { result in
            if case .failure(let error) = result { problem = error.localizedDescription }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [SetupFile.type]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error): problem = error.localizedDescription
            }
        }
        .sheet(item: $review) { review in
            SetupReviewSheet(file: review.file) { switches in add(review.file, switches: switches) }
        }
    }

    private func row(_ setup: Setup) -> some View {
        let isActive = setup.id == values.activeSetup
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: setup.name).fontWeight(.medium).lineLimit(2)
                ArrangementStrip(values: values.previewing(setup))
                if let moment = setup.moment { SetupMomentRow(name: setup.name, moment: moment) { set($0, for: setup) } }
            }
            Spacer(minLength: 0)
            if isActive {
                Label("In use", systemImage: "checkmark").foregroundStyle(.secondary).fixedSize()
            } else {
                Button("Use") { use(setup.id) }.accessibilityLabel("Use \(setup.name)")
            }
            Menu("More for \(setup.name)", systemImage: "ellipsis.circle") {
                Button("Rename…") { (newName, renaming) = (setup.name, setup) }
                Button("Export…") { exported = SetupDocument(file: SetupFile(Setup(name: setup.name, fields: values.previewing(setup).fields))) }
                Picker("Use by itself", selection: Binding { setup.moment?.kind } set: { kind in set(kind.map { SetupMoment(kind: $0) }, for: setup) }) {
                    Text("Never").tag(SetupMoment.Kind?.none)
                    Text("With an external display").tag(Optional(SetupMoment.Kind.display))
                    Text("During set hours").tag(Optional(SetupMoment.Kind.hours))
                }
                Divider()
                Button("Delete", role: .destructive) {
                    navigation.perform("\(setup.name) is deleted. Your pages and options stay.", on: preferences, touching: ["setups", "activeSetup", "setupVisit"].contains) { $0.removeSetup(setup.id) }
                }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 2)
    }

    private func set(_ moment: SetupMoment?, for setup: Setup) {
        guard let index = values.setups.firstIndex(where: { $0.id == setup.id }) else { return }
        preferences.values.setups[index].moment = moment
    }

    private func save() {
        guard !isFull, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        preferences.values.addSetup(named: name)
        name = ""
    }

    private func use(_ id: Setup.ID) {
        preferences.values.switchTo(id)
        guard let setup = values.setups.first(where: { $0.id == id }) else { return }
        AccessibilityNotification.Announcement("\(setup.name) is in use.").post()
    }

    private func open(_ url: URL) {
        do throws(SetupFile.Failure) { review = SetupReview(file: try SetupFile(contentsOf: url)) } catch { problem = error.message }
    }

    private func add(_ file: SetupFile, switches: Bool) {
        guard let id = preferences.values.addSetup(file), switches else { return }
        use(id)
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }
}

/// Says when it comes, with the hours to change.
private struct SetupMomentRow: View {
    let name: String
    let moment: SetupMoment
    let change: (SetupMoment) -> Void

    var body: some View {
        switch moment.kind {
        case .display: Text(moment.text).font(.callout).foregroundStyle(.secondary)
        case .hours:
            HStack(spacing: 6) {
                Text("By itself on weekdays").foregroundStyle(.secondary)
                hours("From", \.from, 0..<moment.until)
                Text("to").foregroundStyle(.secondary)
                hours("Until", \.until, moment.from + 1..<25)
            }
            .font(.callout)
            .lineLimit(1)
        }
    }

    private func hours(_ title: String, _ hour: WritableKeyPath<SetupMoment, Int>, _ range: Range<Int>) -> some View {
        Picker("\(title), \(name)", selection: Binding { moment[keyPath: hour] } set: { new in
            var moment = moment
            moment[keyPath: hour] = new
            change(moment)
        }) {
            ForEach(range, id: \.self) { Text(SetupMoment.name(ofHour: $0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }
}

private struct SetupReview: Identifiable {
    let id = UUID()
    let file: SetupFile
}

/// Says what is inside before anything is added.
struct SetupReviewSheet: View {
    let file: SetupFile
    let add: (_ switches: Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    private var preview: PreferenceValues { PreferenceValues().setting(file.fields) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if file.fields["pages"] != nil {
                        ForEach(Array(preview.pages.enumerated()), id: \.element.id) { index, page in
                            LabeledContent("Page \(index + 1)", value: titles([page.left, page.right].compactMap { $0 }))
                        }
                    }
                    if file.fields["pinned"] != nil { LabeledContent("Header shortcuts", value: titles(preview.pinned)) }
                    if file.fields["compactOrder"] != nil { LabeledContent("While closed", value: titles(preview.compactOrder)) }
                } header: { Text(verbatim: file.name).font(.title3.weight(.semibold)).lineLimit(2) }
                Section {
                    ForEach(file.components, id: \.activity) { activity, count in
                        LabeledContent { Text(options(count)) } label: { Label { Text(activity.title) } icon: { SettingsIcon(.component(activity)) } }
                    }
                    if file.generalCount > 0 { LabeledContent { Text(options(file.generalCount)) } label: { Label { Text("General and alerts") } icon: { SettingsIcon(.general) } } }
                } header: { Text("Options it sets") } footer: {
                    SectionNote(file.skipped == 0 ? "Your notes, places, accounts and shortcuts are not touched."
                        : "Your notes, places, accounts and shortcuts are not touched. \(file.skipped) \(file.skipped == 1 ? "entry" : "entries") in this file cannot be used and will be left out.")
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add") { finish(false) }
                Button("Add and use") { finish(true) }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 460, height: 480)
    }

    private func titles(_ list: [ActivityID]) -> String { list.isEmpty ? "None" : list.map(\.title).formatted(.list(type: .and)) }
    private func options(_ count: Int) -> String { count == 1 ? "1 option" : "\(count) options" }

    private func finish(_ switches: Bool) {
        add(switches)
        dismiss()
    }
}

/// The pages of a setup as small tiles, enough to tell two apart.
private struct ArrangementStrip: View {
    let values: PreferenceValues

    var body: some View {
        ChipFlow(spacing: 5) {
            ForEach(values.pages) { page in
                HStack(spacing: 2) {
                    ForEach([page.left, page.right].compactMap { $0 }) { SettingsIcon(.component($0), size: 16) }
                }
                .padding(3)
                .background(Theme.ink, in: .rect(cornerRadius: 7, style: .continuous))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(values.pages.map { [$0.left, $0.right].compactMap { $0?.title }.formatted(.list(type: .and)) }.joined(separator: ", "))
    }
}

struct SetupDocument: FileDocument {
    static let readableContentTypes = [SetupFile.type]
    let file: SetupFile

    init(file: SetupFile) { self.file = file }

    init(configuration: ReadConfiguration) throws {
        file = try SetupFile(configuration.file.regularFileContents ?? Data())
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: file.data) }

    var fileName: String {
        let name = file.name.map { "/:\\".contains($0) ? "-" : $0 }
        return String(name.drop { $0 == "." })
    }
}
