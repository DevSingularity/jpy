import Foundation

/// The presenter notes of a PowerPoint file, one part for each slide. Keynote exports to this format, notes included.
enum SlideNotes {
    enum Failure: LocalizedError, Equatable {
        case damaged, noNotes
        var errorDescription: String? {
            switch self {
            case .damaged: "That presentation could not be opened."
            case .noNotes: "The slides have no presenter notes."
            }
        }
    }

    /// Slow. Call off the main thread. The file is only read.
    static func script(from file: URL) throws -> String {
        try script { try entry($0, of: file) }
    }

    /// `read` returns one file inside the presentation, nil when there is none.
    static func script(reading read: (String) throws -> Data?) throws -> String {
        guard let deck = try read("ppt/presentation.xml"), let root = try? document(deck).rootElement() else { throw Failure.damaged }
        // Each has a plain id too. The one with a prefix names the file.
        let ids = all(["sldId"], in: root).map { $0.attributes?.first { $0.localName == "id" && $0.prefix?.isEmpty == false }?.stringValue }
        // Many entries can name the same slide, so a small file could become a script without end.
        guard ids.count <= 2000 else { throw ScriptImport.Failure.tooLarge }
        let slides = try links(of: "ppt/presentation.xml", read)
        var hasNotes = false, size = 0
        let parts = try ids.enumerated().compactMap { index, id -> String? in
            guard let slide = id.flatMap({ slides[$0]?.path }), let notesFile = try links(of: slide, read).values.first(where: { $0.type.hasSuffix("/notesSlide") })?.path,
                  let notes = try read(notesFile).map({ paragraphs(in: $0, holder: "body") }), !notes.isEmpty else { return nil }
            hasNotes = true
            let title = try read(slide).map { paragraphs(in: $0, holder: "title").joined(separator: " ") } ?? ""
            let part = (["# " + (title.isEmpty ? "Slide \(index + 1)" : title)] + notes).joined(separator: "\n")
            size += part.utf8.count
            guard size <= ScriptImport.sizeLimit else { throw ScriptImport.Failure.tooLarge }
            return part
        }
        guard hasNotes else { throw Failure.noNotes }
        return parts.joined(separator: "\n\n")
    }

    /// Where a file inside the presentation points to, by relationship.
    private static func links(of path: String, _ read: (String) throws -> Data?) throws -> [String: (type: String, path: String)] {
        let path = path as NSString, folder = path.deletingLastPathComponent
        guard let data = try read("\(folder)/_rels/\(path.lastPathComponent).rels"), let list = try? document(data).rootElement()?.children else { return [:] }
        return list.compactMap { $0 as? XMLElement }.reduce(into: [:]) { result, link in
            guard let id = link.attribute(forName: "Id")?.stringValue, let type = link.attribute(forName: "Type")?.stringValue,
                  let target = link.attribute(forName: "Target")?.stringValue else { return }
            let full = target.hasPrefix("/") ? String(target.dropFirst()) : (("/" + folder + "/" + target) as NSString).standardizingPath.trimmingPrefix("/").description
            result[id] = (type, full)
        }
    }

    /// The text in the placeholders of one kind. The slide number has its own, which is left out.
    private static func paragraphs(in data: Data, holder: String) -> [String] {
        let kinds = holder == "title" ? ["title", "ctrTitle"] : [holder]
        guard let root = try? document(data).rootElement() else { return [] }
        return all(["sp"], in: root)
            .filter { shape in all(["ph"], in: shape).contains { kinds.contains($0.attribute(forName: "type")?.stringValue ?? "") } }
            .flatMap { all(["p"], in: $0) }
            .compactMap { paragraph in
                let text = all(["t", "br"], in: paragraph).map { $0.localName == "br" ? " " : $0.stringValue ?? "" }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }
    }

    /// Everything inside with one of these names, in order. A path search from one paragraph also finds text outside it.
    private static func all(_ names: Set<String>, in element: XMLElement) -> [XMLElement] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.flatMap { names.contains($0.localName ?? "") ? [$0] : all(names, in: $0) }
    }

    /// A file must not make jpy fetch anything.
    private static func document(_ data: Data) throws -> XMLDocument {
        let check = XMLParser(data: data), limits = Limits()
        check.delegate = limits
        check.parse()
        guard !limits.areBroken else { throw Failure.damaged }
        return try XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever)
    }

    /// A few lines of names that stand for each other unpack to gigabytes, and deep nesting ends the app. No presentation has either.
    private final class Limits: NSObject, XMLParserDelegate {
        private(set) var areBroken = false
        private var depth = 0

        private func stop(_ parser: XMLParser) {
            areBroken = true
            parser.abortParsing()
        }

        func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { stop(parser) }
        func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { stop(parser) }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            depth += 1
            if depth > 250 { stop(parser) }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { depth -= 1 }
    }

    private static func entry(_ name: String, of file: URL) throws -> Data? {
        let unzip = Process(), output = Pipe()
        unzip.executableURL = URL(filePath: "/usr/bin/unzip")
        // Brackets and stars in a name would be read as a pattern.
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || "/._-".contains($0) }) else { return nil }
        unzip.arguments = ["-p", file.path, name]
        unzip.standardOutput = output
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        // A slide is a few pages of text. A file that unpacks to more than this is not one.
        let data = try output.fileHandleForReading.read(upToCount: 20_000_000)
        if (data?.count ?? 0) >= 20_000_000 { unzip.terminate() }
        unzip.waitUntilExit()
        return unzip.terminationStatus == 0 ? data : nil
    }
}
