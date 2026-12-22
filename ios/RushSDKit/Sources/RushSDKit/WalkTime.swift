import Foundation

/// Plain coordinate so the core stays free of CoreLocation (and testable anywhere).
public struct Coordinate: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// On-device walk-time estimate from the rider's location to a platform.
/// Location never leaves the phone.
public enum WalkEstimate {
    /// About 4.8 km/h.
    public static let metersPerMinute = 80.0
    /// Campus paths aren't straight lines.
    public static let detourFactor = 1.3

    /// Great-circle distance in meters (haversine).
    public static func distanceMeters(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = 6_371_000.0
        let rad = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * rad
        let dLon = (b.longitude - a.longitude) * rad
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.latitude * rad) * cos(b.latitude * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// Whole minutes, rounded up, clamped to `RiderSettings.walkRange`.
    public static func minutes(from origin: Coordinate, to platform: Coordinate) -> Int {
        let m = distanceMeters(origin, platform) * detourFactor / metersPerMinute
        return RiderSettings.clampWalk(Int(m.rounded(.up)))
    }
}
