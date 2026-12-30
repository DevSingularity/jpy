import AppKit
import UniformTypeIdentifiers

/// Turns a file with text, or the notes of a presentation, into a script.
enum ScriptImport {
    enum Failure: LocalizedError, Equatable {
        case tooLarge, notText, empty
        var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large for a script."
            case .notText: "That file has no text jpy can read."
            case .empty: "That file is empty."
            }
        }
    }

    static let sizeLimit = 5_000_000
    static let types: [UTType] = [.plainText, .rtf] + ["md", "markdown", "docx", "pptx"].compactMap { UTType(filenameExtension: $0) }

    static func script(from url: URL) throws -> PrompterScript {
        // A link is only as large as its own name, so the file it leads to is measured. A pipe or a device has no end to read to.
        let file = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard file.isRegularFile == true else { throw Failure.notText }
        // Pictures make slides large. Only the text inside is read.
        if url.pathExtension.lowercased() == "pptx" { return PrompterScript(title: url.deletingPathExtension().lastPathComponent, text: try SlideNotes.script(from: url)) }
        // The size comes first, so a wrong pick is never read into memory.
        if let size = file.fileSize, size > sizeLimit { throw Failure.tooLarge }
        let text = try text(from: Data(contentsOf: url), type: url.pathExtension.lowercased())
        guard text.contains(where: { !$0.isWhitespace }) else { throw Failure.empty }
        return PrompterScript(title: url.deletingPathExtension().lastPathComponent, text: text)
    }

    static func text(from data: Data, type: String) throws -> String {
        switch type {
        case "rtf":
            guard let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) else { throw Failure.notText }
            return tidy(text.string)
        case "docx":
            guard let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil) else { throw Failure.notText }
            return tidy(text.string)
        case "md", "markdown": return markdown(try plain(data))
        default: return tidy(try plain(data))
        }
    }

    private static func plain(_ data: Data) throws -> String {
        let hasMark = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        if hasMark, let text = String(data: data, encoding: .utf16) { return text }
        if let text = String(data: data, encoding: .utf8) { return text }
        // Old Windows text. A zero byte means it was never text.
        guard !data.contains(0), let text = String(data: data, encoding: .windowsCP1252) else { throw Failure.notText }
        return text
    }

    private static func tidy(_ text: String) -> String {
        text.replacing("\u{FEFF}", with: "").replacing("\r\n", with: "\n").replacing("\r", with: "\n").replacing("\u{2028}", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Keeps the words and the headings, which become parts, and drops the other marks.
    static func markdown(_ text: String) -> String {
        var lines = tidy(text).components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---"), isFrontMatter(lines[1..<end]) { lines.removeSubrange(0...end) }
        let result = lines.compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // A fence has no backtick after its opening ones. Otherwise it is code within the line.
            if trimmed.hasPrefix("```") && !trimmed.drop(while: { $0 == "`" }).contains("`") || trimmed.wholeMatch(of: #/(-\s*){3,}|(\*\s*){3,}|(_\s*){3,}|=+/#) != nil { return nil }
            if let title = ScriptText.heading(trimmed) { return "# " + inline(title) }
            let bare = trimmed.replacing(#/^(>\s*)+/#, with: "").replacing(#/^[-*+]\s+(\[[ xX]\]\s+)?/#, with: "")
            return inline(bare)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "title: Launch" and its lists. Anything else between two rules is the script.
    private static func isFrontMatter(_ lines: ArraySlice<String>) -> Bool {
        let lines = lines.filter { !$0.allSatisfy(\.isWhitespace) }
        return lines.first?.contains(#/^([\w-]+\s*:(\s|$)|#)/#) ?? true && lines.allSatisfy { $0.contains(#/^([\w-]+\s*:(\s|$)|#|\s|-\s)/#) }
    }

    private static func inline(_ line: String) -> String {
        // Reading the marks of a line takes four times as long when it is twice as long.
        guard line.utf8.count <= 20_000 else { return line }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: line, options: options)).map { String($0.characters) } ?? line
    }
}
