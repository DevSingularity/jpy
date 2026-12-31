import SwiftUI

/// Where translations go, and the languages that are still missing for it.
struct TranslationSettings: View {
    let translator: Translator
    @Binding var chosen: String?
    /// What macOS is asking about.
    @State private var download: TranslationPair?
    @State private var state: (pair: TranslationPair, isReady: Bool)?

    var body: some View {
        Section {
            Picker("Translate into", selection: $chosen) {
                Text(translator.automatic.map { "\($0.name), as on this Mac" } ?? "As on this Mac").tag(String?.none)
                Divider()
                ForEach(translator.languages) { Text($0.name).tag(String?($0.id)) }
            }
            // A Mac with only English has no usual second language, so there is nothing to say.
            if state != nil || !translator.hasLanguages {
                LabeledContent {
                    if let (pair, isReady) = state, !isReady { Button("Download") { download = pair }.disabled(download != nil) }
                } label: {
                    Text("Languages on this Mac")
                    Text(stateText)
                }
            }
        } header: { Text("Translations") } footer: {
            SectionNote("Type translate good morning to german in Search, or press Command J on a copy. macOS translates on this Mac, so your words never leave it. Apple may count which languages are used in jpy.")
        }
        .downloadsLanguages($download)
        .task(id: Shown(chosen: chosen, wanted: translator.wanted, isAsking: download != nil)) { state = await translator.usualState() }
        // Chosen in Search, so the press was there.
        .onChange(of: translator.wanted, initial: true) { _, wanted in if let wanted { download = wanted } }
        .onDisappear { translator.wanted = nil }
    }

    private var stateText: String {
        guard let (pair, isReady) = state else { return "Loading languages" }
        return isReady ? "\(pair.name) is ready, also without the internet." : "\(pair.name) is not here yet. macOS downloads it from Apple once, which can take some minutes."
    }

    private struct Shown: Equatable {
        let chosen: String?
        let wanted: TranslationPair?
        let isAsking: Bool
    }
}
