import Foundation

/// One thing that can be done with a result, as shown after Command K.
struct QuickItemAction: Equatable {
    enum Command: Equatable { case run, second, look, copyPath, copyFile, keyword, shortcut, edit, quit, restart, forget }

    let command: Command
    let title: String
    var keys = ""
    /// The keyword or shortcut it has now.
    var detail = ""
}

/// What stands beside the results.
enum QuickPane: Equatable {
    /// With the chosen place in the list.
    case preview, actions(QuickItem, Int), recording(QuickItem, HotKeyCenter.Action)
    /// What a script printed, from this line on.
    case output(QuickItem, Int)
}

extension QuickModel {
    /// Groups in the order they are shown.
    func actions(for item: QuickItem, pastes: Bool) -> [[QuickItemAction]] {
        var using = item.isUsable ? [QuickItemAction(command: .run, title: primaryTitle(item, pastes: pastes), keys: "↩")] : []
        if let second = secondaryTitle(item, pastes: pastes) { using.append(.init(command: .second, title: second, keys: "⌘↩")) }
        if item.file != nil {
            using.append(.init(command: .look, title: "Quick Look", keys: "⌘Y"))
            using.append(.init(command: .copyFile, title: "Copy file"))
        }
        if item.path != nil { using.append(.init(command: .copyPath, title: "Copy path", keys: "⌥⌘C")) }

        var keeping: [QuickItemAction] = []
        if item.takesKeyword {
            let keyword = keyword(of: item)
            keeping.append(.init(command: .keyword, title: keyword.isEmpty ? "Add a keyword" : "Change keyword", detail: keyword))
        }
        if let action = item.shortcutAction {
            let key = shortcut(of: action)
            keeping.append(.init(command: .shortcut, title: key == nil ? "Record a shortcut" : "Change shortcut", detail: key?.label ?? ""))
        }
        if item.isEditable { keeping.append(.init(command: .edit, title: "Edit in Settings")) }
        if hasUsed(item) { keeping.append(.init(command: .forget, title: "Forget I used it")) }

        var ending: [QuickItemAction] = []
        if case .app(let app) = item.content, isRunning(app) {
            ending = [.init(command: .quit, title: "Quit"), .init(command: .restart, title: "Restart")]
        }
        return [using, keeping, ending].filter { !$0.isEmpty }
    }

    /// False when every action stands below the results already.
    func hasMoreActions(_ item: QuickItem) -> Bool { actions(for: item, pastes: true).joined().contains { $0.keys.isEmpty } }

    func toggleActions() {
        if case .actions = pane { return pane = .preview }
        guard let selected, !actions(for: selected, pastes: true).isEmpty else { return }
        pane = .actions(selected, 0)
    }

    func moveInActions(by offset: Int, pastes: Bool) {
        guard case .actions(let item, let place) = pane else { return }
        pane = .actions(item, min(max(place + offset, 0), actions(for: item, pastes: pastes).joined().count - 1))
    }

    /// Runs the chosen one, or the one that was clicked.
    func runAction(_ clicked: Int? = nil, paster: Paster) {
        guard case .actions(let item, let place) = pane else { return }
        let all = actions(for: item, pastes: isDemo || paster.pastes).flatMap { $0 }
        pane = .preview
        guard all.indices.contains(clicked ?? place) else { return }
        run(all[clicked ?? place].command, on: item, paster: paster)
    }

    private func run(_ command: QuickItemAction.Command, on item: QuickItem, paster: Paster) {
        switch command {
        case .run: run(item, paster: paster)
        case .second: run(item, secondary: true, paster: paster)
        case .look: if let file = item.file { look(at: file) }
        case .copyPath: copyPath(item, paster: paster)
        case .copyFile: copyFile(item, paster: paster)
        case .keyword: askForKeyword(item)
        case .shortcut: if let action = item.shortcutAction { pane = .recording(item, action) }
        case .edit: editInSettings()
        // Chosen from a list, so there is nothing left to ask.
        case .quit, .restart: if case .app(let app) = item.content { quit(app, reopens: command == .restart, paster: paster) }
        case .forget: forget(item)
        }
    }
}

extension QuickItem {
    var path: String? {
        switch content {
        case .app(let app): app.path
        case .file(let file): file.path
        case .script(let script): script.path
        default: nil
        }
    }

    var isEditable: Bool {
        switch content {
        case .snippet: true
        case .link(let link, _): !isFallback && link != .maps
        default: false
        }
    }
}
