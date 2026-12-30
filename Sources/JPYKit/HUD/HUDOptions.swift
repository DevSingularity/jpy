/// What people can change about alerts. Every value needs a default.
struct HUDOptions: Codable, Equatable {
    /// Volume and brightness. macOS shows its own, so they start with replacing those.
    var showsLevels = false
}

extension PreferenceValues {
    var showsLevels: Bool { showsHUD && hudOptions.showsLevels }

    /// Without its own alerts jpy leaves the keys to macOS, so the two go together.
    var replacesSystemAlerts: Bool {
        get { showsLevels && replacesSystemHUD }
        set {
            replacesSystemHUD = newValue
            if newValue { (showsHUD, hudOptions.showsLevels) = (true, true) }
        }
    }
}
