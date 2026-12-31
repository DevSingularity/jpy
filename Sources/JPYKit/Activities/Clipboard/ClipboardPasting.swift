import AppKit
import SwiftUI

// MARK: Whether Return may paste

extension ClipboardModel {
    var canPaste: Bool {
        _ = accessChanges
        return isTrusted()
    }

    /// What Return does. Without Accessibility it can only copy.
    var pastesDirectly: Bool { preferences.values.pastesDirectly && canPaste }

    /// Among chosen apps, one set to Ask First can still refuse after the click.
    var isSure: Bool { isDemo || AppAccess.system.reach != .chosenApps }

    /// Return should paste, and macOS does not let it.
    var isHeldBack: Bool { preferences.values.pastesDirectly && !canPaste }

    /// Once, when the history opens again after a copy had to be pasted by hand.
    var offersPasting: Bool { isHeldBack && options.pasteOffer == .due }

    func settleOffer() { preferences.values.clipboardOptions.pasteOffer = .settled }

    /// macOS explains the rest in its own question.
    func turnOnPasting() {
        settleOffer()
        isAwaitingAccess = true
        if !isDemo { askForAccess() }
    }

    func accessChanged() {
        accessChanges += 1
        guard isAwaitingAccess, isTrusted() else { return }
        isAwaitingAccess = false
        say(.clipboard("Pasting is on", leading: "Allowed", symbol: "checkmark.circle.fill"))
    }

    /// Using a copy while the offer is on screen is an answer too.
    func dueOffer() {
        guard isHeldBack else { return }
        switch options.pasteOffer {
        case .waiting: preferences.values.clipboardOptions.pasteOffer = .due
        case .due where openBrowsers > 0: settleOffer()
        case .due, .settled: break
        }
    }

    func onlyCopied() {
        guard isHeldBack else { return }
        dueOffer()
        say(.onlyCopied)
        AccessibilityNotification.Announcement("Copied. Command V pastes it.").post()
    }

    func watchAccess() {
        guard accessObserver == nil else { return }
        // Sent when the Accessibility list changes, a moment before the new answer is ready.
        accessObserver = DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.accessChanged()
            }
        }
    }
}

// MARK: Several at once, and pictures

extension ClipboardModel {
    /// Everything chosen in one paste, in the order it was copied.
    func useChosen(presses: Bool, with paster: Paster) {
        let items = finder.chosen
        guard !isDemo, !isPasting, !items.isEmpty else { return }
        isPasting = true
        let pressing = paster.pressingPaste
        Task {
            var entries: [ClipboardEntry] = []
            for item in items {
                // Also waits until a picture is on disk, where it is pasted from.
                var payload = await payload(for: item)
                payload.image = nil
                entries.append(ClipboardEntry(item: item, payload: payload))
            }
            isPasting = false
            catchUp()
            finder.chooseNone()
            let objects = ClipboardWriter.objects(together: entries, pictures: imageURL)
            if presses { return _ = pressing.paste { $0.writeObjects(objects) } }
            put { $0.writeObjects(objects) }
            onlyCopied()
            paster.dismiss()
        }
    }

    /// The chosen form of one copy, or of several as one text.
    func useForm(presses: Bool, with paster: Paster) {
        let chosen = finder.chosen, place = finder.actionIndex
        guard let subject = finder.subject, forms.indices.contains(place) else { return }
        guard !isDemo, !isPasting else { return }
        let items = chosen.count > 1 ? chosen : [subject]
        let all = chosen.count > 1 ? [] : ClipboardForm.all(for: subject).map(\.form)
        let form = all.indices.contains(place) ? all[place] : nil, later = shownLater
        var reworded: String?
        if case .reworded(let rewording) = later {
            reworded = rewritten(rewording, of: subject)
            guard reworded != nil else { return }
        }
        isPasting = true
        let pressing = paster.pressingPaste
        Task {
            var texts: [String] = []
            for item in items {
                let isCut = item.isTruncated && item.kind == .text
                texts.append(isCut ? await payload(for: item).text : ClipboardForm.source(item))
            }
            var table: PictureTable?
            switch later {
            case .table:
                table = await wholeTable(of: subject)
                guard table != nil else { return isPasting = false }
            case .translated:
                guard let translated = await translated(texts[0], of: subject) else { return isPasting = false }
                texts = [translated]
            case .reworded, nil: break
            }
            isPasting = false
            catchUp()
            finder.showPreview()
            finder.chooseNone()
            let text = if let reworded { reworded } else if later != nil { texts[0] } else if let form { form.applied(to: texts[0], of: subject) ?? texts[0] } else { ClipboardJoin.allCases[place].joined(texts.filter { !$0.isEmpty }) }
            let write = { (pasteboard: NSPasteboard) in
                if let table { table.write(to: pasteboard) } else { pasteboard.setString(text, forType: .string) }
            }
            if presses { return _ = pressing.paste(write) }
            put(write)
            onlyCopied()
            paster.dismiss()
        }
    }

    /// Returns once the picture is in the folder, or could not be put there.
    func savePicture(_ item: ClipboardItem) async {
        guard !isDemo, item.kind == .image else { return }
        let type = item.image.map { ($0 as NSString).pathExtension } ?? "png", folder = picturesFolder
        let name = (item.name ?? "Image").replacing(#/[\/:]/#, with: "-")
        let data = await payload(for: item).image
        let isSaved = await Task.detached(priority: .userInitiated) {
            data.flatMap { try? ShelfMade.save($0, named: name, type: type, in: folder) } != nil
        }.value
        let result = isSaved ? "Saved in Pictures, jpy" : "The picture was not saved"
        if openBrowsers > 0 { message = result } else { say(.clipboard(isSaved ? "In Pictures" : "Not saved", leading: "Image")) }
    }
}
