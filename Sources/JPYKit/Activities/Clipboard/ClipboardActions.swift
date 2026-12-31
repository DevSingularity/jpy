import AppKit

/// One thing that can be done with a copy, as shown in the action list and the context menu.
struct ClipboardAction: Equatable {
    let command: ClipboardCommand
    let title: String
    var keys = ""
}

extension ClipboardItem {
    /// Longer text is not something people edit in a notch or save as a snippet.
    private static let editable = 200_000

    var isEditable: Bool { (kind == .text || kind == .link || kind == .color) && bytes <= Self.editable }

    /// A name to start from, cut between words.
    var shortTitle: String {
        guard title.count > 40 else { return title }
        let start = title.prefix(40)
        return String(start.lastIndex(of: " ").map { start[..<$0] } ?? start)
    }

    /// What Command O goes to.
    var address: URL? { kind == .link ? URL(string: text) : code.flatMap(ShelfPasteboard.webURL) }

    /// What Shift changes about Return. nil when it makes no difference.
    func other(pastesPlain: Bool) -> String? {
        switch kind {
        case .image: found?.isEmpty == false ? "its text" : nil
        case .file: "path"
        case .text where isRich: pastesPlain ? "styled" : "plain"
        case .text, .link, .color: nil
        }
    }
}

extension ClipboardModel {
    /// What Return does, and what Command Return does instead. The second is nil when macOS does not let jpy paste.
    var verbs: (use: String, other: String?) {
        pastesDirectly ? ("Paste", "Copy") : ("Copy", canPaste ? "Paste" : nil)
    }

    /// Groups in the order they are shown.
    func actions(for item: ClipboardItem) -> [[ClipboardAction]] {
        let verbs = verbs
        var using = [ClipboardAction(command: .use, title: verbs.use, keys: "↩")]
        if let other = verbs.other { using.append(.init(command: .useOther, title: other, keys: "⌘↩")) }
        if let other = item.other(pastesPlain: options.pastesPlain) {
            using.append(.init(command: .usePlain, title: "\(verbs.use) \(other)", keys: "⇧↩"))
            if pastesDirectly {
                let title = item.kind == .image ? "Copy its text" : item.kind == .file ? "Copy path" : "Copy plain"
                using.append(.init(command: .copyPlain, title: title, keys: "⌘T"))
            }
        }
        if hasForms(item) { using.append(.init(command: .forms, title: "\(verbs.use) as", keys: "⌘J")) }
        if let code = item.code, !code.isEmpty {
            using.append(.init(command: .copyCode, title: item.address == nil ? "Copy text in QR code" : "Copy address in QR code"))
        }
        if item.kind == .file {
            using.append(.init(command: .open, title: "Show in Finder", keys: "⌘O"))
        } else if item.address != nil {
            using.append(.init(command: .open, title: item.kind == .link ? "Open link" : "Open address in QR code", keys: "⌘O"))
        }

        var changing: [ClipboardAction] = []
        if item.isEditable { changing.append(.init(command: .edit, title: "Edit, then \(verbs.use.lowercased())", keys: "⌘E")) }
        changing.append(.init(command: .name, title: item.name == nil ? "Name" : "Change name", keys: "⌘N"))
        if item.isEditable, saveSnippet != nil { changing.append(.init(command: .snippet, title: "Save as snippet", keys: "⌘S")) }

        if item.kind == .image { changing.append(.init(command: .savePicture, title: "Save in Pictures", keys: "⌘S")) }

        var keeping = [ClipboardAction(command: .pin, title: item.isPinned ? "Unpin" : "Pin", keys: "⌘P")]
        if !options.groups.isEmpty { keeping.append(.init(command: .group, title: "Pin to the next group", keys: "⌘G")) }
        keeping.append(.init(command: .delete, title: "Delete", keys: "⌘⌫"))
        return [using, changing, keeping]
    }

    /// Only spans that would remove something the shorter one before it would not.
    var recentDeletes: [(action: ClipboardAction, count: Int)] {
        var last = 0
        return ClipboardSpan.allCases.compactMap { span in
            let count = recent(span).count
            guard count > last else { return nil }
            last = count
            return (ClipboardAction(command: .deleteRecent(span), title: span.title), count)
        }
    }

    /// Runs one key or button of the history.
    func perform(_ command: ClipboardCommand, with paster: Paster) {
        message = nil
        finder.finish()
        switch finder.pane {
        case .preview: browse(command, paster)
        case .actions: choose(command, paster)
        case .forms: chooseForm(command, paster)
        case .edit, .name, .snippet:
            switch command {
            case .escape: finder.showPreview()
            case .use, .useOther: finishDraft(command, paster)
            default: break
            }
        }
    }

    private func browse(_ command: ClipboardCommand, _ paster: Paster) {
        if !finder.chosenIDs.isEmpty {
            let only = finder.chosen.count == 1 ? finder.chosen.first : nil
            switch command {
            case .use, .usePlain, .useOther, .copy, .copyPlain: if let only { return run(command, on: only, with: paster) }
            default: break
            }
            switch command {
            case .use, .usePlain: return useChosen(presses: pastesDirectly, with: paster)
            case .useOther: return useChosen(presses: !pastesDirectly && canPaste, with: paster)
            case .copy, .copyPlain: return useChosen(presses: false, with: paster)
            case .delete: return delete(finder.chosen)
            case .escape: return finder.chooseNone()
            case .forms: return showForms()
            // These are for one copy.
            case .actions, .name, .snippet, .savePicture, .edit, .pin, .group, .open, .copyCode: return
            case .mark, .move, .extend, .pick, .filter, .undo, .deleteRecent: break
            }
        }
        switch command {
        case .move(let offset): finder.move(by: offset)
        case .mark: finder.mark()
        case .extend(let offset): finder.choose(to: finder.index + offset)
        case .filter(let offset): finder.stepFilter(by: offset)
        case .escape: if !finder.escape() { paster.dismiss() }
        case .undo: undoDelete()
        case .deleteRecent(let span): delete(recent(span))
        case .pick(let index):
            guard finder.results.indices.contains(index) else { return }
            finder.select(at: index)
            run(.use, on: finder.results[index], with: paster)
        default: if let item = finder.selected { run(command, on: item, with: paster) }
        }
    }

    private func choose(_ command: ClipboardCommand, _ paster: Paster) {
        guard let item = finder.subject else { return finder.showPreview() }
        let actions = actions(for: item).flatMap { $0 } + recentDeletes.map(\.action)
        switch command {
        case .move(let offset), .extend(let offset): finder.actionIndex = min(max(finder.actionIndex + offset, 0), actions.count - 1)
        case .actions, .escape: finder.showPreview()
        default:
            let picked = command == .use && actions.indices.contains(finder.actionIndex) ? actions[finder.actionIndex].command : command
            finder.showPreview()
            browse(picked, paster)
        }
    }

    /// What the list of other ways shows. Long copies are cut here and whole when pasted.
    var forms: [(title: String, text: String)] {
        guard finder.chosen.count < 2 else {
            let texts = finder.chosen.map(ClipboardForm.source).filter { !$0.isEmpty }
            return ClipboardJoin.allCases.map { ($0.title, $0.joined(texts)) }
        }
        guard let item = finder.subject else { return [] }
        let forms = ClipboardForm.all(for: item).map { (title: $0.form.title, text: $0.text) }
        return translates(item) ? forms + [("Translated", translation.flatMap { $0.id == item.id ? $0.outcome.message : nil } ?? "Translating")] : forms
    }

    private func showForms() {
        guard let item = finder.chosen.first ?? finder.selected else { return }
        guard finder.chosen.count > 1 || hasForms(item) else { return message = "There is no other way to paste this" }
        finder.show(.forms, for: item)
    }

    private func chooseForm(_ command: ClipboardCommand, _ paster: Paster) {
        switch command {
        case .move(let offset), .extend(let offset): finder.actionIndex = min(max(finder.actionIndex + offset, 0), forms.count - 1)
        case .forms, .escape: finder.showPreview()
        case .use: useForm(presses: pastesDirectly, with: paster)
        case .useOther: useForm(presses: !pastesDirectly && canPaste, with: paster)
        case .copy: useForm(presses: false, with: paster)
        default: break
        }
    }

    func run(_ command: ClipboardCommand, on item: ClipboardItem, with paster: Paster) {
        switch command {
        case .use: paste(item, with: paster)
        case .usePlain: paste(item, isShiftDown: true, with: paster)
        case .useOther: useOther(item, nil, paster)
        case .copy: copy(item, dismiss: paster.dismiss)
        case .copyPlain: if item.other(pastesPlain: false) != nil { copy(item, plain: true, dismiss: paster.dismiss) }
        case .copyCode: copyCode(item, dismiss: paster.dismiss)
        case .open: open(item, paster)
        case .actions: finder.show(.actions, for: item)
        case .forms: showForms()
        case .name: finder.show(.name, for: item, draft: item.name ?? "")
        case .snippet where item.kind == .image, .savePicture: Task { await savePicture(item) }
        case .snippet: if item.isEditable, saveSnippet != nil { finder.show(.snippet, for: item, draft: item.shortTitle) }
        case .edit: edit(item)
        case .pin: togglePin(item)
        case .group: stepGroup(item)
        case .delete: delete(item)
        case .mark, .move, .extend, .pick, .filter, .escape, .undo, .deleteRecent: break
        }
    }

    private func useOther(_ item: ClipboardItem, _ payload: ClipboardPayload?, _ paster: Paster) {
        if pastesDirectly || !canPaste { copy(item, payload, dismiss: paster.dismiss) } else { press(item, payload, plain: options.isPlain(item.kind), with: paster) }
    }

    private func open(_ item: ClipboardItem, _ paster: Paster) {
        guard !isDemo, item.kind == .file || item.address != nil else { return }
        paster.dismiss()
        if let address = item.address {
            NSWorkspace.shared.open(address)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(item.files.map { URL(fileURLWithPath: $0) })
        }
    }

    // MARK: Typing

    private func edit(_ item: ClipboardItem) {
        guard item.isEditable else { return }
        Task {
            let payload = await payload(for: item)
            guard finder.pane == .preview, finder.selected?.id == item.id else { return }
            finder.show(.edit, for: item, draft: payload.text)
        }
    }

    private func finishDraft(_ command: ClipboardCommand, _ paster: Paster) {
        guard let item = finder.subject else { return finder.showPreview() }
        let draft = finder.draft, isChanged = draft != finder.original
        switch finder.pane {
        case .name:
            rename(item, to: draft)
            finder.showPreview()
        case .snippet:
            let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            Task {
                let isSaved = saveSnippet?(name, await payload(for: item).text) ?? false
                message = isSaved ? "Saved for Search" : "The snippet was not saved"
            }
            finder.showPreview()
        case .edit:
            guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            finder.showPreview()
            guard isChanged, let entry = ClipboardReader.entry(for: .string(draft, rich: []), source: .edited, date: .now) else {
                return run(command, on: item, with: paster)
            }
            if options.keepsHistory, !isDemo { keep(entry) }
            if command == .use { paste(entry.item, entry.payload, with: paster) } else { useOther(entry.item, entry.payload, paster) }
        case .preview, .actions, .forms: break
        }
    }
}

extension Paster {
    /// Presses the keys even where Return only copies, and only in the app that is in front now.
    var pressingPaste: Paster {
        let preferences = Preferences(defaults: nil)
        preferences.values.pastesDirectly = true
        return Paster(preferences: preferences, front: front, aim: aim ?? front.app(), dismiss: dismiss)
    }
}
