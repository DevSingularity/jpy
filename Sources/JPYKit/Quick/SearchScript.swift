import Foundation

/// A script with the header Raycast reads, described at github.com/raycast/script-commands.
struct SearchScript: Equatable, Sendable {
    /// `silent` closes Search and says the last line in the notch, `compact` stays open for it, `full` shows everything.
    enum Mode: Sendable { case silent, compact, full }

    struct Argument: Equatable, Sendable {
        var blank: Blank
        /// What the script gets for each choice.
        var values: [String: String] = [:]
        var isEncoded = false

        func value(_ typed: String?) -> String {
            let value = typed.map { values[$0] ?? $0 } ?? ""
            return isEncoded ? value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~"))) ?? value : value
        }
    }

    let path: String
    var title = ""
    var mode = Mode.compact
    var package: String?
    var summary: String?
    var emoji: String?
    var arguments: [Argument] = []
    var needsConfirmation = false
    /// Where it runs. Its own folder unless the header says something else.
    var folder: String
    private var interpreter: String?

    /// nil without the header, which is how a folder can hold other files too. A page that only shows a header is no script either.
    init?(path: String, text: String) {
        self.path = path
        folder = (path as NSString).deletingLastPathComponent
        var fields: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline).prefix(200) {
            // Behind #, //, -- or whatever else starts a comment in the language.
            guard let match = line.prefixMatch(of: #/[^\w@]*@raycast\.(\w+)[ \t]+(.+)/#) else { continue }
            let name = String(match.1)
            if fields[name] == nil { fields[name] = match.2.trimmingCharacters(in: .whitespaces) }
        }
        guard fields["schemaVersion"] == "1", let title = fields["title"], !title.isEmpty else { return nil }
        self.title = title
        // One that refreshes by itself runs when it is asked to.
        mode = switch fields["mode"] { case "silent": .silent; case "fullOutput": .full; default: .compact }
        (package, summary) = (fields["packageName"], fields["description"])
        // Pictures are left out, so nothing is loaded from the web.
        emoji = fields["icon"].flatMap { $0.count == 1 && $0.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 127 } ? $0 : nil }
        needsConfirmation = fields["needsConfirmation"] == "true"
        arguments = (1...3).compactMap { number in fields["argument\(number)"].flatMap { Argument($0, number: number) } }
        if let other = fields["currentDirectoryPath"] {
            let whole = (other as NSString).expandingTildeInPath
            folder = whole.hasPrefix("/") ? whole : URL(fileURLWithPath: folder).appending(path: other).standardizedFileURL.path
        }
        interpreter = text.hasPrefix("#!") ? text.dropFirst(2).prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces) : path.hasSuffix(".applescript") ? "/usr/bin/osascript" : nil
        guard interpreter != nil || ["sh", "bash", "command"].contains((path as NSString).pathExtension) else { return nil }
    }

    /// Reads only the top, where the header is.
    init?(file path: String) {
        // A pipe would keep whoever reads it waiting.
        guard (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 16_384), !data.contains(0) else { return nil }
        self.init(path: path, text: String(decoding: data, as: UTF8.self))
    }

    /// Everything with a header in these folders, by title.
    static func all(in folders: [String]) -> [SearchScript] {
        var found: [String: SearchScript] = [:]
        for folder in folders {
            let files = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
            var count = 0
            while count < 3000, let file = files?.nextObject() as? URL {
                count += 1
                if ["node_modules", "venv"].contains(file.lastPathComponent) { files?.skipDescendants() }
                guard !file.lastPathComponent.contains(".template."), (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                found[file.path] = found[file.path] ?? SearchScript(file: file.path)
            }
        }
        return found.values.sorted { ($0.title.lowercased(), $0.path) < ($1.title.lowercased(), $1.path) }
    }

    /// For the shell, with everything in quotes, so no argument can become a command.
    func line(_ answers: [String: String] = [:]) -> String {
        let start = interpreter ?? (FileManager.default.isExecutableFile(atPath: path) ? nil : "/bin/bash")
        let words = [path] + arguments.map { $0.value(answers[$0.blank.id]) }
        return "cd \(Self.quoted(folder)) && \(start.map { $0 + " " } ?? "")\(words.map(Self.quoted).joined(separator: " "))"
    }

    private static func quoted(_ text: String) -> String { "'" + text.replacing("'", with: "'\\''") + "'" }
}

private extension SearchScript.Argument {
    init?(_ json: String, number: Int) {
        guard let fields = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return nil }
        let type = fields["type"] as? String
        var blank = Blank(id: "argument\(number)", title: (fields["placeholder"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Argument \(number)")
        blank.usual = fields["optional"] as? Bool == true ? "" : nil
        blank.isSecret = type == "password" || fields["secure"] as? Bool == true
        var values: [String: String] = [:]
        if type == "dropdown" {
            for entry in fields["data"] as? [[String: Any]] ?? [] {
                guard let title = entry["title"] as? String, let value = entry["value"] as? String, values[title] == nil else { continue }
                blank.choices.append(title)
                values[title] = value
            }
        }
        self.init(blank: blank, values: values, isEncoded: fields["percentEncoded"] as? Bool == true)
    }
}

extension ScriptOutput {
    /// What a script says in one line: its last one, or how it went. The end of a very long output is not known.
    var summary: String {
        let line = truncated ? nil : text.split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }
        return line.map { String($0.trimmingCharacters(in: .whitespaces).prefix(200)) } ?? (status.succeeded ? "Done" : status.title)
    }
}

extension ScriptRunner {
    /// For scripts people start themselves. They may take their time, and do not hold up the Script component.
    static let commands = ScriptRunner(timeout: .seconds(600), byteLimit: 262_144, environment: environment, queue: DispatchQueue(label: "dev.devsingularity.jpy.commands", qos: .userInitiated, attributes: .concurrent))

    /// An app opened from Finder has no language set, and many scripts then print letters wrong.
    private static var environment: [String: String] {
        let name = Locale.current.identifier(.icu).prefix { $0 != "@" } + ".UTF-8", isKnown = FileManager.default.fileExists(atPath: "/usr/share/locale/\(name)")
        return ProcessInfo.processInfo.environment.merging(["LANG": isKnown ? String(name) : "en_US.UTF-8"]) { old, _ in old }
    }
}
