import Foundation

// Codable mirrors of docs/API.md. Epoch-second fields decode to `Date`
// (use `RushJSON.decoder`). Tested against real Worker responses in Tests/.../Fixtures.

public enum DataSource: String, Codable, Sendable {
    case live
    case schedule
}

public enum Direction: String, Codable, CaseIterable, Sendable {
    /// Toward UTC.
    case north
    /// Toward 12th & Imperial / San Ysidro (every train stops at Nobel Dr).
    case south
}

public struct Arrival: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let tripId: String
    public let arrivalTime: Date
    public let headsign: String
    public let direction: Int
    public let source: DataSource
    public let delaySeconds: Int?

    public var id: String { "\(tripId)@\(Int(arrivalTime.timeIntervalSince1970))" }
    public var isLive: Bool { source == .live }

    public init(tripId: String, arrivalTime: Date, headsign: String, direction: Int = 0,
                source: DataSource = .schedule, delaySeconds: Int? = nil) {
        self.tripId = tripId
        self.arrivalTime = arrivalTime
        self.headsign = headsign
        self.direction = direction
        self.source = source
        self.delaySeconds = delaySeconds
    }
}

public struct Platform: Codable, Equatable, Hashable, Sendable {
    public let stopId: String
    public let label: String

    public init(stopId: String, label: String) {
        self.stopId = stopId
        self.label = label
    }
}

public struct Station: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let north: Platform?
    public let south: Platform?

    public func platform(_ direction: Direction) -> Platform? {
        direction == .north ? north : south
    }
}

public struct StationsResponse: Codable, Equatable, Sendable {
    public let defaultStationId: String
    public let stations: [Station]
}

public struct Stop: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let lat: Double?
    public let lon: Double?
    public let headsigns: [String]

    public var coordinate: Coordinate? {
        guard let lat, let lon else { return nil }
        return Coordinate(latitude: lat, longitude: lon)
    }
}

public struct StopsResponse: Codable, Equatable, Sendable {
    public let stops: [Stop]
}

public struct PlatformArrivals: Codable, Equatable, Sendable {
    public let stopId: String
    public let label: String
    public let arrivals: [Arrival]

    public init(stopId: String, label: String, arrivals: [Arrival]) {
        self.stopId = stopId
        self.label = label
        self.arrivals = arrivals
    }
}

/// `GET /v1/station-arrivals`: both directions for one station.
public struct StationArrivals: Codable, Equatable, Sendable {
    public let stationId: String
    public let stationName: String
    public let generatedAt: Date
    public let source: DataSource
    public let feedTimestamp: Date?
    public let north: PlatformArrivals?
    public let south: PlatformArrivals?

    public init(stationId: String, stationName: String, generatedAt: Date, source: DataSource,
                feedTimestamp: Date? = nil, north: PlatformArrivals?, south: PlatformArrivals?) {
        self.stationId = stationId
        self.stationName = stationName
        self.generatedAt = generatedAt
        self.source = source
        self.feedTimestamp = feedTimestamp
        self.north = north
        self.south = south
    }

    public func platform(_ direction: Direction) -> PlatformArrivals? {
        direction == .north ? north : south
    }
}

/// `GET /v1/arrivals`: one platform.
public struct ArrivalsResponse: Codable, Equatable, Sendable {
    public let stopId: String
    public let stopName: String
    public let generatedAt: Date
    public let source: DataSource
    public let feedTimestamp: Date?
    public let arrivals: [Arrival]
}

public struct ServiceAlert: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let header: String
    public let description: String
    public let start: Date?
    public let end: Date?
}

public struct AlertsResponse: Codable, Equatable, Sendable {
    public let alerts: [ServiceAlert]
}

public struct Health: Codable, Equatable, Sendable {
    public let ok: Bool
    public let source: DataSource
    public let feedAgeSeconds: Int?
    /// Why the backend's last feed fetch failed; nil when healthy.
    public let feedError: String?
    public let staticVersion: String?
}

public struct APIErrorBody: Codable, Equatable, Sendable {
    public let error: String
}

public enum RushJSON {
    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }
}
