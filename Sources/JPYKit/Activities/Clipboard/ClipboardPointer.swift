import AppKit
import SwiftUI

/// Clicks, drags out and the context menu for one copy.
struct ClipboardPointer: NSViewRepresentable {
    let item: ClipboardItem
    let model: ClipboardModel
    /// Kept open while the menu is up.
    var state: NotchState?
    var press: (NSEvent.ModifierFlags) -> Void = { _ in }
    /// Receives the number of clicks and the window they were in.
    let click: (Int, NSWindow?) -> Void
    let menu: (NSWindow?) -> [ActionMenuItem?]

    func makeNSView(context: Context) -> PointerView { PointerView(self) }
    func updateNSView(_ view: PointerView, context: Context) { view.parent = self }

    final class PointerView: NSView, NSDraggingSource {
        var parent: ClipboardPointer
        private var pressed: NSEvent?

        init(_ parent: ClipboardPointer) {
            self.parent = parent
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            pressed = event
            parent.press(event.modifierFlags)
        }

        override func mouseUp(with event: NSEvent) {
            guard pressed != nil else { return }
            pressed = nil
            if bounds.contains(convert(event.locationInWindow, from: nil)) { parent.click(event.clickCount, window) }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressed,
                  hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 3 else { return }
            pressed = nil
            let picture = parent.model.dragPicture(for: parent.item)
            let origin = convert(start.locationInWindow, from: nil)
            let size = ShelfActions.fit(picture.size, in: CGRect(x: 0, y: 0, width: 96, height: 72)).size
            let frame = CGRect(x: origin.x - size.width / 2, y: origin.y - size.height / 2, width: size.width, height: size.height)
            let items = parent.model.dragObjects(for: parent.item).enumerated().map { index, object in
                let item = NSDraggingItem(pasteboardWriter: object)
                let offset = CGFloat(min(index, 4)) * 5
                item.setDraggingFrame(frame.offsetBy(dx: offset, dy: offset), contents: picture)
                return item
            }
            if !items.isEmpty { beginDraggingSession(with: items, event: start, source: self) }
        }

        override func rightMouseDown(with event: NSEvent) {
            parent.press([])
            let menu = NSMenu()
            for item in parent.menu(window) { menu.addItem(item ?? .separator()) }
            let state = parent.state
            // Returns once the menu has closed.
            state?.holds += 1
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            state?.holds -= 1
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }
    }
}

extension ClipboardModel {
    fileprivate func dragPicture(for item: ClipboardItem) -> NSImage {
        if let image = pictures.cached(item, .preview) ?? pictures.cached(item, .row) { return image }
        if let path = item.files.first { return pictures.fileIcon(path) }
        return pictures.appIcon(item.source.bundleID) ?? NSWorkspace.shared.icon(for: .plainText)
    }

    /// Shared by the browser and the tile, which has no place to type or undo in. nil is a separator.
    func menu(for item: ClipboardItem, paster: Paster, isInBrowser: Bool = false) -> [ActionMenuItem?] {
        var groups = actions(for: item).map { group in
            group.filter { isInBrowser || ![.edit, .name, .snippet].contains($0.command) }.map { action in
                if action.command == .group { return groupMenu(for: item) }
                return ActionMenuItem(title: action.title) { self.run(action.command, on: item, with: paster) }
            }
        }
        if isInBrowser {
            groups.append(recentDeletes.map { entry in
                ActionMenuItem(title: "\(entry.action.title) (\(entry.count))") { self.perform(entry.action.command, with: paster) }
            })
        }
        return Array(groups.filter { !$0.isEmpty }.map { $0.map(Optional.some) }.joined(separator: [nil]))
    }

    private func groupMenu(for item: ClipboardItem) -> ActionMenuItem {
        let menu = ActionMenuItem(title: "Pin to") {}
        menu.submenu = NSMenu()
        for group in options.groups {
            let entry = ActionMenuItem(title: group.title) { self.setPinned(true, group: group.id, for: item) }
            entry.state = item.group == group.id ? .on : .off
            menu.submenu?.addItem(entry)
        }
        return menu
    }
}
