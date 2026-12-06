import Foundation

/// Light, Dark, or follow the iPhone. Stored in UserDefaults and applied with `preferredColorScheme`.
public enum AppearancePreference: String, CaseIterable, Sendable, Codable, Identifiable {
    case system
    case light
    case dark

    public static let storageKey = "lojoAppearance"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// A missing or unknown value follows the system. Nothing here forces Dark.
    public static func load(from defaults: UserDefaults = .standard) -> AppearancePreference {
        guard let raw = defaults.string(forKey: storageKey) else { return .system }
        return AppearancePreference(rawValue: raw) ?? .system
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}
