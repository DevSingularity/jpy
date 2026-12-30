import SwiftUI
import Testing
@testable import JPYKit

@MainActor
struct NotchHUDTests {
    private let hud = HUDCenter()

    private func event(_ kind: HUDEvent.Kind, _ text: String) -> HUDEvent {
        HUDEvent(kind: kind, symbol: "circle", tint: .red, text: text)
    }

    @Test func anAlertReturnsAfterTheVolume() async throws {
        hud.show(event(.limit, "alert"), for: 60)
        hud.show(event(.volume, "50"), for: 0.05)
        #expect(hud.current?.text == "50")
        try await eventually("The alert is back") { hud.current?.text == "alert" }
    }

    @Test func theAlertSurvivesEveryStepOfTheVolume() async throws {
        hud.show(event(.limit, "alert"), for: 60)
        for level in 1...5 { hud.show(event(.volume, "\(level)"), for: 0.05) }
        #expect(hud.current?.text == "5")
        try await eventually("The alert is back") { hud.current?.text == "alert" }
    }

    @Test func anAlertWaitsForWhatThePersonDoes() async throws {
        hud.show(event(.brightness, "50"), for: 0.05)
        hud.show(event(.limit, "alert"), for: 60)
        #expect(hud.current?.text == "50")
        try await eventually("The alert follows") { hud.current?.text == "alert" }
    }

    /// It returns once, for the time it had left, and then the island is quiet.
    @Test func everythingEnds() async throws {
        hud.show(event(.limit, "alert"), for: 0.1)
        hud.show(event(.volume, "50"), for: 0.05)
        try await eventually("The alert is back") { hud.current?.text == "alert" }
        try await eventually("Nothing is left") { hud.current == nil }
    }

    @Test func theNewestAlertWins() async throws {
        hud.show(event(.limit, "old"), for: 60)
        hud.show(event(.limit, "new"), for: 0.05)
        #expect(hud.current?.text == "new")
        try await eventually("The old one stays away") { hud.current == nil }
    }
}
