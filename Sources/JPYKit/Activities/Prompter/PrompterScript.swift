import Foundation

struct PrompterScript: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Empty uses the first words of the text.
    var title = ""
    var text = ""
    /// Target length in seconds. nil reads at the chosen speed.
    var length: Int?
    /// The word the reader stopped at. nil starts from the top.
    var place: Int?

    var name: String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let line = ScriptText.withoutCues(String(text.prefix(400))).split(whereSeparator: \.isNewline)
            .map { ScriptText.heading(String($0)) ?? $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        guard let line else { return "Untitled" }
        guard line.count > 32 else { return line }
        let cut = line.prefix(32)
        return (cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut).trimmingCharacters(in: .whitespaces) + "…"
    }

    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }
}

/// Every script and which one is open. There is always one.
struct ScriptLibrary: Codable, Equatable {
    private(set) var scripts: [PrompterScript]
    private(set) var selectedID: UUID

    init(_ first: PrompterScript = PrompterScript()) {
        scripts = [first]
        selectedID = first.id
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        scripts = try values.decode([PrompterScript].self, forKey: .scripts)
        if scripts.isEmpty { scripts = [PrompterScript()] }
        selectedID = try values.decodeIfPresent(UUID.self, forKey: .selectedID) ?? scripts[0].id
        if !scripts.contains(where: { $0.id == selectedID }) { selectedID = scripts[0].id }
    }

    var selected: PrompterScript {
        get { scripts.first { $0.id == selectedID } ?? scripts[0] }
        set { if let index = scripts.firstIndex(where: { $0.id == selectedID }) { scripts[index] = newValue } }
    }

    mutating func select(_ id: UUID) {
        if scripts.contains(where: { $0.id == id }) { selectedID = id }
    }

    /// Opens the new script. An untouched blank one gives up its place.
    mutating func add(_ script: PrompterScript) {
        scripts.removeAll { $0.isBlank && $0.title.isEmpty }
        scripts.append(script)
        selectedID = script.id
    }

    /// Returns where it was, so it can be put back.
    mutating func removeSelected() -> (script: PrompterScript, index: Int) {
        let index = scripts.firstIndex { $0.id == selectedID } ?? 0
        let script = scripts.remove(at: index)
        if scripts.isEmpty { scripts = [PrompterScript()] }
        selectedID = scripts[min(index, scripts.count - 1)].id
        return (script, index)
    }

    mutating func restore(_ script: PrompterScript, at index: Int) {
        scripts.removeAll { $0.isBlank && $0.title.isEmpty }
        scripts.insert(script, at: min(index, scripts.count))
        selectedID = script.id
    }
}
