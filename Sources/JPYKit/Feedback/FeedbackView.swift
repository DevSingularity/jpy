import SwiftUI
import UniformTypeIdentifiers

struct FeedbackView: View {
    static let size = CGSize(width: 520, height: 600)

    @Bindable var model: FeedbackModel
    let close: () -> Void
    @State private var isChoosing = false
    @State private var isTargeted = false

    var body: some View {
        Group {
            if let channel = model.draft.handedTo { FeedbackHandedOver(model: model, channel: channel, close: close) } else { editor }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Kind", selection: $model.kind) { ForEach(FeedbackKind.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Kind of feedback")
            writing
            media
            if model.kind == .bug { details }
            Spacer(minLength: 0)
            ForEach([model.problem, model.saveProblem].compactMap(\.self), id: \.self) { Caution($0, isError: true).fixedSize(horizontal: false, vertical: true) }
            sending
        }
        .padding(20)
        .overlay { if isTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 3).padding(6).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL, .image], isTargeted: $isTargeted, perform: drop)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { if case .success(let urls) = $0 { model.add(urls) } }
    }

    private var writing: some View {
        FeedbackEditor(text: $model.text, label: model.kind.prompt, pasteMedia: { model.paste() })
            .overlay(alignment: .topLeading) {
                if model.text.isEmpty {
                    Text(model.kind.prompt).font(.system(size: 14)).foregroundStyle(.secondary).padding(.horizontal, 11).padding(.vertical, 8)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 110, maxHeight: .infinity)
            .background(.background, in: .rect(cornerRadius: 8, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.quaternary) }
    }

    private var media: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 10) { ForEach(model.attachments) { item in FeedbackThumbnail(item: item) { model.remove(item.id) } } }.padding(.top, 6).padding(.trailing, 8)
                }
                .scrollIndicators(.never)
                ForEach(failures, id: \.self) { Caution($0).fixedSize(horizontal: false, vertical: true) }
            }
            HStack(spacing: 8) {
                Button("Choose files…") { isChoosing = true }
                Button("Add a picture of my layout", action: model.addPanel).help("Your pages and look, filled with sample data. Nothing of yours is in it")
                Text("Or drop or paste files.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// Each reason once, however many files have it.
    private var failures: [String] {
        model.attachments.reduce(into: []) { if case .failed(let reason) = $1.state, !$0.contains(reason) { $0.append(reason) } }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Add details about this Mac", isOn: $model.addsDetails)
            if model.addsDetails {
                Text(model.details.joined(separator: "\n"))
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 20)
                    .accessibilityLabel("Exactly this is added: " + model.details.joined(separator: ", "))
            }
        }
    }

    private var sending: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing leaves this Mac until you continue. GitHub then opens with your text filled in. It needs a free account, and everyone can read what you post.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if model.offersEmail { Button("Write an email…", action: model.writeEmail).disabled(!model.canSend) }
                Button("Continue on GitHub", action: model.openGitHub)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canSend)
                    .help(model.isWorking ? "Waiting for your pictures and videos" : model.canSend ? "⌘↩" : "Write something first")
            }
            .controlSize(.large)
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self), provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in model.add([url]) } } }
            } else {
                _ = provider.loadDataRepresentation(for: .image) { data, _ in if let data { Task { @MainActor in model.add(picture: data) } } }
            }
        }
        return !providers.isEmpty
    }
}

private struct FeedbackThumbnail: View {
    let item: FeedbackModel.Attachment
    var remove: (() -> Void)?

    private var name: String { item.kind == .video ? "Video" : "Picture" }
    private var state: String {
        switch item.state {
        case .working: "being prepared"
        case .ready: "ready"
        case .failed: "cannot be added"
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.quaternary)
            if let preview = item.preview { Image(decorative: preview, scale: 2).resizable().scaledToFill() }
            switch item.state {
            case .working: ProgressView().controlSize(.small)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .ready: if item.kind == .video { Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white, .black.opacity(0.6)) }
            }
        }
        .frame(width: 104, height: 66)
        .clipShape(.rect(cornerRadius: 7, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.quaternary) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(state)")
        .overlay(alignment: .topTrailing) {
            if let remove {
                Button("Remove \(name.lowercased())", systemImage: "xmark.circle.fill", action: remove)
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).foregroundStyle(.white, .black.opacity(0.7))
                    .frame(width: 24, height: 24).contentShape(.rect)
                    .offset(x: 9, y: -9.5)
            }
        }
    }
}

/// What is left to do elsewhere. jpy cannot see whether it was done, so it keeps everything until it is told.
private struct FeedbackHandedOver: View {
    let model: FeedbackModel
    let channel: FeedbackDraft.Channel
    let close: () -> Void

    private var count: Int { model.files.count }
    private var notes: [String] {
        (model.files.contains { $0.lastPathComponent == FeedbackIssue.textFile } ? ["Your text is too long for GitHub's address, so all of it is also in \(FeedbackIssue.textFile), one of these files."] : [])
            + (count > 1 ? ["Some browsers take only one file at a time. Then drag the others in from Finder."] : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(channel == .gitHub ? "Finish it in your browser" : "Finish it in your mail app").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text("What you wrote stays here until you click \"I sent it\".").foregroundStyle(.secondary)
            }
            if channel == .gitHub { gitHubSteps } else { step(1, "Look over the draft and press **Send**.") }
            Spacer()
            HStack {
                Button("Back to my text", action: model.keepEditing).keyboardShortcut(.cancelAction)
                Spacer()
                Button("I sent it") { model.finish(); close() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canFinish).help("Removes the text and files from jpy")
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var gitHubSteps: some View {
        step(1, "Sign in to GitHub if it asks.")
        if count > 0 {
            step(2, "Click the field **Pictures and videos** and press **⌘V**. \(count == 1 ? "Your file is" : "Your \(count) files are") on the clipboard.")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { ForEach(model.attachments.filter { $0.state == .ready }.prefix(4)) { FeedbackThumbnail(item: $0) } }
                HStack(spacing: 8) {
                    Button("Copy again", action: model.copyFiles)
                    Button("Show in Finder", action: model.showFiles)
                }
                ForEach(notes, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.leading, 34)
        }
        step(count > 0 ? 3 : 2, "Press **Create**. Then everyone can read it.")
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.callout.weight(.semibold)).monospacedDigit().frame(width: 24, height: 24).background(.quaternary, in: .circle)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
