import Foundation

public enum DisplayMode: String, Codable, CaseIterable, Sendable {
    /// "4 min": time until the trolley reaches the station (same for every rider).
    case countdown
    /// "7:54": the arrival time itself.
    case clock
}

/// Everything the rider chooses in the app. Shared with widgets via an App Group.
/// Decoding is forgiving: missing keys fall back to defaults, so new fields never
/// break settings saved by an older build.
public struct RiderSettings: Codable, Equatable, Sendable {
    public static let walkRange = 1...30
    public static let defaultStationId = "central-campus"

    public var stationId: String
    public var northLabel: String
    public var southLabel: String
    /// Walk time to the platform when location is off. Default 5 min.
    public var walkMinutes: Int
    public var displayMode: DisplayMode
    /// Rider opted in to estimating walk time from their location (on device only).
    public var useLocation: Bool

    public init(stationId: String = RiderSettings.defaultStationId,
                northLabel: String = "UTC",
                southLabel: String = "Nobel",
                walkMinutes: Int = 5,
                displayMode: DisplayMode = .countdown,
                useLocation: Bool = false) {
        self.stationId = stationId
        self.northLabel = northLabel
        self.southLabel = southLabel
        self.walkMinutes = Self.clampWalk(walkMinutes)
        self.displayMode = displayMode
        self.useLocation = useLocation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RiderSettings()
        self.init(
            stationId: try c.decodeIfPresent(String.self, forKey: .stationId) ?? d.stationId,
            northLabel: try c.decodeIfPresent(String.self, forKey: .northLabel) ?? d.northLabel,
            southLabel: try c.decodeIfPresent(String.self, forKey: .southLabel) ?? d.southLabel,
            walkMinutes: try c.decodeIfPresent(Int.self, forKey: .walkMinutes) ?? d.walkMinutes,
            displayMode: (try? c.decodeIfPresent(DisplayMode.self, forKey: .displayMode)) ?? d.displayMode,
            useLocation: try c.decodeIfPresent(Bool.self, forKey: .useLocation) ?? d.useLocation
        )
    }

    public static func clampWalk(_ minutes: Int) -> Int {
        min(max(minutes, walkRange.lowerBound), walkRange.upperBound)
    }

    /// The rider's label, or the default when it is blank.
    public func label(_ direction: Direction) -> String {
        let label = (direction == .north ? northLabel : southLabel).trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty { return label }
        return direction == .north ? "UTC" : "Nobel"
    }

    /// Walk time to use right now: the location estimate when the rider opted in
    /// and one is available, otherwise the walk time they set.
    public func effectiveWalkMinutes(locationEstimate: Int?) -> Int {
        if useLocation, let est = locationEstimate { return Self.clampWalk(est) }
        return Self.clampWalk(walkMinutes)
    }
}

/// Persists settings in UserDefaults (use the App Group suite so widgets can read them).
public struct SettingsStore {
    public static let key = "rushsd.riderSettings.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func load() -> RiderSettings {
        guard let data = defaults.data(forKey: Self.key),
              let s = try? JSONDecoder().decode(RiderSettings.self, from: data) else { return RiderSettings() }
        return s
    }

    public func save(_ settings: RiderSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
