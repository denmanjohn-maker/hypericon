import Foundation

/// Which version of a theme's artwork is drawn. Raw values match the folder that holds it: light artwork is at
/// the top of a theme's folder, dark artwork in its `dark/` subfolder.
public enum Appearance: String, Codable, CaseIterable, Sendable {
    case light, dark

    /// Whether macOS is in dark mode right now, read from the global `AppleInterfaceStyle` default. When the
    /// system switches automatically (Auto appearance), this reflects the current state.
    public static var currentSystem: Appearance {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle")?.lowercased() == "dark" ? .dark : .light
    }

    /// The distributed notification macOS posts when light or dark mode changes.
    public static let systemChangedNotification = Notification.Name("AppleInterfaceThemeChangedNotification")
}

/// The user's choice: follow macOS, or always use one appearance.
public enum AppearancePreference: String, Codable, CaseIterable, Sendable {
    case system, light, dark

    /// The appearance to draw when macOS is in `system`.
    public func resolve(system: Appearance) -> Appearance {
        switch self {
        case .system: return system
        case .light: return .light
        case .dark: return .dark
        }
    }
}
