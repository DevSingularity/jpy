import AppKit

/// What other programs, a sync or a second Mac do to the files, and the folder somebody chose for them.
extension NotesModel {
    /// Now, or as soon as the files are known.
    func whenReady(_ act: @escaping () -> Void) {
        guard folder != nil, !isListed else { return act() }
        waiting.append(act)
        if listing == nil { look(sorts: true) }
    }

    /// Reads again what changed on disk. Notes with something unsaved are left alone, and saving them keeps both texts.
    func look(sorts: Bool) {
        guard !isDemo else { return }
        guard let folder else { return lookAtOwn() }
        if isListed { freshen() }
        listing?.cancel()
        listing = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { Result { try folder.list() } }.value
            guard !Task.isCancelled, let self else { return }
            listing = nil
            take(found, sorts: sorts)
        }
    }

    /// macOS often reports one change several times.
    func heard() {
        guard isVisible, isListed, folder != nil else { return }
        freshen()
        listing?.cancel()
        listing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self else { return }
            listing = nil
            look(sorts: false)
        }
    }

    /// The open note as its file is now.
    func freshen() {
        // An input method still composes here, or something waits to be saved.
        guard !isDemo, !note.needsSaving, editor?.hasMarkedText() != true else { return }
        guard folder != nil else {
            if note.file != nil, store.file(note.id)?.stamp != note.file?.stamp { notes[index] = load(note.id) }
            return
        }
        if let file = note.file, let now = NoteFile(file.url), now.stamp != file.stamp || loadState != .loaded, loadState != .inCloud || !now.isInCloud {
            notes[index].file = now
            notes[index].state = .notLoaded
        }
        loadSelected()
    }

    func loadSelected() {
        guard folder != nil, loadState == .notLoaded, let file = note.file else { return }
        let reading = NoteFolder.read(file.url)
        show(reading, in: note.id)
        guard case .inCloud = reading else { return }
        let id = note.id
        Task { [weak self] in
            let words = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: NoteFolder.read(file.url, waits: true)) }
            }
            guard let self, notes.first(where: { $0.id == id })?.state == .inCloud else { return }
            show(words, in: id)
            if id == selectedID { cursor = (text as NSString).length }
        }
    }

    private func show(_ reading: NoteFolder.Reading, in id: Int) {
        change(id) { note in
            switch reading {
            case .text(let text, let file): (note.text, note.saved, note.file, note.state) = (text, text, file, .loaded)
            case .inCloud: note.state = .inCloud
            case .missing: note.state = .unreadable("It is no longer there.")
            case .unreadable(let message): note.state = .unreadable(message)
            case .refused(let message): note.state = .refused(message)
            }
        }
    }

    // MARK: The list

    private func take(_ found: Result<[NoteFile], any Error>, sorts: Bool) {
        guard case .success(let files) = found else {
            keepPendingLines()
            // Text that no file has stays in sight, and is tried again.
            guard case .failure(let error) = found, !notes.contains(where: \.needsSaving) else { return }
            let blank = Note(id: newID)
            (folderFailure, isListed, notes, selectedID) = (error.localizedDescription, false, [blank], blank.id)
            return
        }
        let isFirst = !isListed, before = isFirst ? [] : notes
        merge(files, into: before, sorts: sorts || isFirst)
        folderFailure = nil
        guard isFirst else {
            if !notes.contains(where: { $0.id == selectedID }) { selectedID = notes[0].id }
            return loadSelected()
        }
        isListed = true
        let place = store.placeInFolder(), last = notes.first { $0.file?.url.path == place?.path }
        (selectedID, cursor) = (last?.id ?? notes[0].id, last == nil ? 0 : max(0, place?.cursor ?? 0))
        loadSelected()
        let acts = waiting
        waiting = []
        bringBackUnsaved()
        acts.forEach { $0() }
        let lines = pendingLines
        pendingLines = []
        lines.forEach { _ = append($0) }
    }

    private func merge(_ found: [NoteFile], into before: [Note], sorts: Bool) {
        // jpy itself may have written or renamed one since the folder was listed.
        let files = found.compactMap { NoteFile($0.url) }
        var known = Dictionary(before.compactMap { note in note.file.map { ($0.url.path, note) } }) { first, _ in first }
        // Renamed elsewhere: another name on the same file.
        var moved = Dictionary(known.values.filter { NoteFile($0.file!.url) == nil }.map { ($0.file!.number, $0) }) { first, _ in first }
        var next = newID
        let listed = files.map { file -> Note in
            if let note = known.removeValue(forKey: file.url.path) { return fresh(note, file) }
            if var note = moved.removeValue(forKey: file.number) {
                known[note.file!.url.path] = nil
                note.name = file.name
                return fresh(note, file)
            }
            defer { next += 1 }
            return Note(id: next, name: file.name, file: file)
        }
        let taken = Set(listed.map(\.id))
        // Not in the list: not written yet, too old for it, or gone.
        let others = before.filter { note in
            guard !taken.contains(note.id) else { return false }
            guard let file = note.file else { return !note.text.isEmpty || note.id == selectedID }
            return note.needsSaving || NoteFile(file.url) != nil
        }
        let places = Dictionary(uniqueKeysWithValues: before.enumerated().map { ($1.id, $0) })
        let all = others + listed
        // While somebody looks at the list, no row changes its place.
        notes = sorts ? all : all.enumerated().sorted { (places[$0.element.id] ?? -1, $0.offset) < (places[$1.element.id] ?? -1, $1.offset) }.map(\.element)
        if notes.isEmpty { notes = [Note(id: next, state: .loaded)] }
    }

    private func fresh(_ note: Note, _ file: NoteFile) -> Note {
        var note = note
        // Saving compares with the file itself, so the old stamp may stay.
        guard !note.needsSaving else { return note }
        if note.file?.stamp != file.stamp, note.id != selectedID || editor?.hasMarkedText() != true {
            note.state = .notLoaded
            if note.id != selectedID { (note.text, note.saved) = ("", nil) }
        }
        note.file = file
        return note
    }

    /// jpy's own folder is only looked at when Notes opens.
    private func lookAtOwn() {
        guard isListed else { return }
        let ids = Set(store.ids())
        var all = notes.filter { ids.contains($0.id) || $0.saved == nil || $0.needsSaving }.map { note in
            note.needsSaving || note.file != nil && store.file(note.id)?.stamp == note.file?.stamp || !ids.contains(note.id) ? note : load(note.id)
        }
        all += ids.subtracting(all.map(\.id)).map(load)
        notes = all.isEmpty ? [Note(id: 1, state: .loaded)] : all.sorted { $0.id < $1.id }
        if !notes.contains(where: { $0.id == selectedID }) { (selectedID, cursor) = (notes[0].id, 0) }
    }

    // MARK: Files

    /// New files end as most do here.
    var ending: String {
        let endings = Set(notes.compactMap { $0.file?.url.pathExtension.lowercased() })
        return endings == ["txt"] ? "txt" : "md"
    }

    /// A new note takes its name from the first line. While it is open that line still changes, so the file is named when somebody leaves it.
    func nameFile(isDone: Bool) {
        guard let folder, note.name == nil, let file = note.file, loadState == .loaded, !note.needsSaving else { return }
        guard let line = note.firstLine else {
            guard text.isEmpty else { return }
            try? folder.removeBlank(file)
            if NoteFile(file.url) == nil { (notes[index].file, notes[index].saved) = (nil, nil) }
            return
        }
        let named = (try? folder.rename(file, to: NoteName.file(line))) ?? file
        notes[index].file = named
        if isDone { notes[index].name = named.name }
    }

    func open(_ file: NoteFile) {
        // The number too, because most disks find Plan.md under plan.md.
        if let note = notes.first(where: { $0.file?.url.path == file.url.path || $0.file?.number == file.number }) { return select(note.id) }
        insert(Note(id: newID, name: file.name, file: file))
        loadSelected()
        cursor = (text as NSString).length
    }

    /// Opens what Search found, with the cursor at the words.
    func open(_ url: URL, at place: Int) {
        whenReady { [self] in
            if let note = notes.first(where: { self.url(of: $0).path == url.path }) { select(note.id) } else {
                guard folder != nil, let file = NoteFile(url) else { return }
                open(file)
            }
            cursor = min(place, (text as NSString).length)
        }
    }

    /// The note of the day. Its file is made with the first word, so a template of Obsidian still finds the place empty.
    func openToday(now: Date = .now) {
        let name = NoteName.daily(options.dailyName, on: now)
        whenReady { [self] in
            guard let folder else { return open(heading: name.split(separator: "/").last.map(String.init) ?? name) }
            if let note = notes.first(where: { $0.file == nil && $0.name == name }) { return select(note.id) }
            if let file = folder.file(named: name) { return open(file) }
            insert(Note(id: newID, name: name, state: .loaded))
        }
    }

    /// For Search, also while Notes is not in use.
    func pages() async -> [NoteSearch.Page] {
        flush()
        let folder = options.folder.map { NoteFolder(url: URL(fileURLWithPath: $0, isDirectory: true)) }
        return await Task.detached(priority: .userInitiated) { [store] in folder.map(NoteSearch.pages) ?? NoteSearch.pages(in: store) }.value
    }

    // MARK: Another folder

    /// The notes there are now, to offer them to another folder. Read from disk, because Notes may not be in use.
    func present() -> [(name: String?, text: String)] {
        flush()
        if let path = options.folder {
            let files = (try? NoteFolder(url: URL(fileURLWithPath: path, isDirectory: true)).list()) ?? []
            return files.reversed().compactMap { file in
                guard case .text(let text, _) = NoteFolder.read(file.url), !text.isEmpty else { return nil }
                return (file.name, text)
            }
        }
        return store.ids().compactMap { id in
            guard case .loaded(let text) = store.load(id), !text.isEmpty else { return nil }
            return (nil, text)
        }
    }

    /// Changes where notes live, with a copy of these. Nothing is moved or deleted. Returns how many could not be copied.
    func move(to path: String?, copying texts: [(name: String?, text: String)]) -> Int {
        let failures = texts.filter { !copy($0, to: path) }.count
        preferences.values.notesOptions.folder = path
        if hasOpened { changeFolder() }
        return failures
    }

    private func copy(_ note: (name: String?, text: String), to path: String?) -> Bool {
        let line = Note(id: 0, text: note.text).firstLine.map(NoteName.file)
        guard let path else {
            // There the first line is the name, so one that is only the name of a file goes on top.
            let text = note.name.map { $0 == line ? note.text : "\($0)\n\(note.text)" } ?? note.text, ids = store.ids()
            if ids.contains(where: { store.load($0) == .loaded(text) }) { return true }
            return (try? store.save(text, id: (ids.max() ?? 0) + 1)) != nil
        }
        let folder = NoteFolder(url: URL(fileURLWithPath: path, isDirectory: true)), name = note.name ?? line ?? "Note"
        // Chosen a second time, the copies are there already.
        if let file = folder.file(named: name), case .text(note.text, _) = NoteFolder.read(file.url) { return true }
        return (try? folder.create(note.text, name: name, ending: "md")) != nil
    }
}
