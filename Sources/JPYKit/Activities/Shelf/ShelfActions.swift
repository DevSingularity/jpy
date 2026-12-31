import AppKit

/// The AppKit side of the shelf: drags, menus and system panels. Lives as long as the model,
/// so a panel that outlasts the view can still release its hold.
@MainActor
final class ShelfActions: NSObject {
    enum Hold { case menu, share, openPanel, preview }

    weak var state: NotchState?
    /// The notch and a window can both show the shelf. Each adds its views here.
    let keyboards = NSHashTable<NSView>.weakObjects()
    let shareAnchors = NSHashTable<NSView>.weakObjects()
    private var keyboard: NSView? { inUse(keyboards) }
    private var shareAnchor: NSView? { inUse(shareAnchors) }
    private unowned let model: ShelfModel
    /// With whom each hold was taken, so the same one gets it back.
    private var holds: [Hold: Holder] = [:]
    private struct Holder { weak var state: NotchState? }
    private var picker: NSSharingServicePicker?
    private var draggedOut: Set<UUID> = []
    private var dragBegan = ShelfArrivals.now
    private var offered = NSDragOperation.copy

    init(model: ShelfModel) { self.model = model }

    // MARK: Holds

    /// Safe to call twice, so the count can never drift. A window that closed no longer counts as holding.
    func hold(_ reason: Hold) {
        guard holds[reason]?.state == nil, let state = (keyboard as? ShelfKeyboard.KeyView)?.state ?? state else { return }
        holds[reason] = Holder(state: state)
        state.holds += 1
    }

    func release(_ reason: Hold) {
        holds.removeValue(forKey: reason)?.state?.holds -= 1
    }

    /// The one in the window that was just used.
    private func inUse(_ views: NSHashTable<NSView>) -> NSView? {
        let shown = views.allObjects.filter { $0.window != nil }, window = NSApplication.shared.currentEvent?.window
        return shown.first { $0.window === window } ?? shown.first { $0.window?.isKeyWindow == true } ?? shown.first
    }

    func viewDisappeared() {
        model.preview = nil
        [.menu, .share, .preview].forEach(release)
    }

    // MARK: Commands

    func open(_ items: [ShelfItem]) {
        items.compactMap(\.url).forEach { NSWorkspace.shared.open($0) }
    }

    func openSelection() { open(model.usableSelection) }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting(model.usableSelection.compactMap { $0.file?.url })
    }

    func copySelection() {
        let items = model.usableSelection
        guard !items.isEmpty else { return }
        Clipboard.write { $0.writeObjects(items.map(\.payload)) }
    }

    /// Returns false when this Mac cannot send them.
    @discardableResult
    func airDrop(_ items: [ShelfItem]) -> Bool {
        let payload = items.map(\.payload)
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: payload) else { return false }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: payload)
        return true
    }

    /// Paths for files, addresses for links, and text as it is.
    func copyPaths(of items: [ShelfItem], to pasteboard: NSPasteboard = Clipboard.general) {
        let lines = items.map { item in
            switch item.content {
            case .file(let file): file.path
            case .link(let link): link.url.absoluteString
            case .text(let text): text
            }
        }
        Clipboard.write(to: pasteboard) { $0.setString(lines.joined(separator: "\n"), forType: .string) }
    }

    func removeSelection() { model.remove(model.selection) }

    func togglePreview() {
        model.preview = model.preview == nil ? model.usableSelection.lazy.compactMap { $0.file?.url }.first : nil
        if model.preview != nil { NSApp.activate(ignoringOtherApps: true) }
    }

    func addFiles() {
        guard holds[.openPanel] == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose files to keep on the shelf"
        // The island floats above the menu bar and would cover the panel.
        if let island = keyboard?.window?.level { panel.level = .init(rawValue: island.rawValue + 1) }
        hold(.openPanel)
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [self] response in
            MainActor.assumeIsolated {
                release(.openPanel)
                if response == .OK { model.add(files: panel.urls) }
            }
        }
    }

    /// Shares the selection, or everything when nothing is selected.
    func share(from anchor: NSView? = nil) {
        let items = model.selection.isEmpty ? model.usable : model.usableSelection
        guard !items.isEmpty, let view = anchor ?? shareAnchor, view.window != nil else { return }
        let picker = NSSharingServicePicker(items: items.map(\.payload))
        picker.delegate = self
        self.picker = picker
        hold(.share)
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    // MARK: Pointer

    func focus() {
        // A press on the shelf means the share menu is gone, even if it never reported back.
        release(.share)
        guard let keyboard, let window = keyboard.window else { return }
        window.makeKey()
        window.makeFirstResponder(keyboard)
    }

    func beginDrag(of id: UUID, from view: NSView, event: NSEvent) {
        if !model.selection.contains(id) { model.select(id) }
        carry(model.usableSelection, from: view, frame: view.bounds, event: event)
    }

    /// Everything at once, fanned out under the pointer.
    func beginDragOfAll(from view: NSView, event: NSEvent) {
        let point = view.convert(event.locationInWindow, from: nil)
        carry(model.carried, from: view, frame: CGRect(x: point.x - 36, y: point.y - 36, width: 72, height: 72), event: event)
    }

    private func carry(_ items: [ShelfItem], from view: NSView, frame: CGRect, event: NSEvent) {
        guard !items.isEmpty else { return }
        let dragged = items.enumerated().map { index, item in
            let image = model.thumbnails[item.id]?.image ?? Self.placeholder(for: item)
            let offset = CGFloat(min(index, 4)) * 6
            let dragItem = NSDraggingItem(pasteboardWriter: item.payload)
            dragItem.setDraggingFrame(Self.fit(image.size, in: frame).offsetBy(dx: offset, dy: offset), contents: image)
            return dragItem
        }
        draggedOut = Set(items.map(\.id))
        dragBegan = ShelfArrivals.now
        offered = model.operations(for: items)
        let session = view.beginDraggingSession(with: dragged, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    static func fit(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return bounds }
        let scale = min(bounds.width / size.width, bounds.height / size.height, 1)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }

    private static func placeholder(for item: ShelfItem) -> NSImage {
        if let file = item.file { return NSWorkspace.shared.icon(forFile: file.path) }
        let symbol = item.url == nil ? "text.alignleft" : "link"
        let style = NSImage.SymbolConfiguration(pointSize: 28, weight: .semibold).applying(.init(paletteColors: [.white]))
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style) ?? NSImage()
    }

    // MARK: Menu

    func menu(for id: UUID, in view: NSView) -> NSMenu {
        if !model.selection.contains(id) { model.select(id) }
        let items = model.usableSelection
        let hasFiles = items.contains { $0.file != nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        func add(_ title: String, isEnabled: Bool, _ action: @escaping @MainActor () -> Void) {
            let item = ActionMenuItem(title: title, run: action)
            item.isEnabled = isEnabled
            menu.addItem(item)
        }
        add("Open", isEnabled: items.contains { $0.url != nil }) { [self] in openSelection() }
        add("Quick Look", isEnabled: hasFiles) { [self] in togglePreview() }
        add("Show in Finder", isEnabled: hasFiles) { [self] in showInFinder() }
        menu.addItem(.separator())
        add("Copy", isEnabled: !items.isEmpty) { [self] in copySelection() }
        if hasFiles {
            add("Copy path", isEnabled: true) { [self] in copyPaths(of: model.usableSelection) }
            add("Zip", isEnabled: true) { [self] in model.zip(model.usableSelection.compactMap { $0.file?.url }) }
        }
        let pictures = items.compactMap { $0.file?.url }.filter(ShelfPicture.canChange)
        if !pictures.isEmpty {
            let kinds = NSMenu()
            for kind in ShelfPicture.Kind.allCases {
                kinds.addItem(ActionMenuItem(title: kind.title) { [self] in model.makePictures(kind, from: pictures) })
            }
            let parent = NSMenuItem(title: pictures.count == 1 ? "New picture" : "New pictures", action: nil, keyEquivalent: "")
            parent.submenu = kinds
            menu.addItem(parent)
        }
        let large = items.compactMap { $0.file?.url }.filter(ShelfSmaller.canChange)
        if !large.isEmpty {
            let purposes = NSMenu()
            for purpose in ShelfSmaller.Purpose.allCases {
                purposes.addItem(ActionMenuItem(title: purpose.title) { [self] in model.makeSmaller(large, for: purpose) })
            }
            let parent = NSMenuItem(title: "Make smaller", action: nil, keyEquivalent: "")
            parent.submenu = purposes
            menu.addItem(parent)
        }
        add("AirDrop", isEnabled: !items.isEmpty) { [self] in airDrop(model.usableSelection) }
        add("Share…", isEnabled: !items.isEmpty) { [self, weak view] in share(from: view) }
        menu.addItem(.separator())
        add("Remove from shelf", isEnabled: true) { [self] in removeSelection() }
        return menu
    }
}

extension ShelfActions: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? offered : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        // Empty when the drop was refused or cancelled.
        if !operation.isEmpty { model.draggedOut(draggedOut, operation: operation, asksFirst: ClickedApp.asksAboutCopies(at: screenPoint), since: dragBegan) }
        draggedOut = []
    }

    /// Option copies and Command moves, unless there is only one answer. Then a key held by chance must not refuse the drop.
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { offered == .copy }
}

extension ShelfActions: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) { hold(.menu) }
    func menuDidClose(_ menu: NSMenu) { release(.menu) }
}

extension ShelfActions: @preconcurrency NSSharingServicePickerDelegate {
    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        release(.share)
        self.picker = nil
    }
}
