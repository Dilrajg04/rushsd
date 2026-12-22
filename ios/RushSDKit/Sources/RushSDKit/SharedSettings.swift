import Foundation

/// Storage shared by the app and its widgets through an App Group (works on free Apple accounts too).
public enum SharedSettings {
    /// Must match `com.apple.security.application-groups` in ios/RushSD/project.yml.
    public static let appGroup = "group.com.dilrajgrewal.rushsd"

    public static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    /// For the app: shared storage, keeping settings saved by builds that predate the App Group.
    public static func migratedDefaults() -> UserDefaults {
        let shared = defaults
        migrate(from: .standard, to: shared)
        return shared
    }

    static func migrate(from old: UserDefaults, to shared: UserDefaults) {
        guard shared.data(forKey: SettingsStore.key) == nil,
              let saved = old.data(forKey: SettingsStore.key) else { return }
        shared.set(saved, forKey: SettingsStore.key)
    }
}
