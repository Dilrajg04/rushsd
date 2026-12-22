import Foundation

/// What a widget shows at one moment. No WidgetKit here, so all of it is unit-tested.
public struct WidgetBoard: Equatable, Sendable {
    public let date: Date
    /// nil when there is nothing truthful to show (never loaded, or the saved times ran out).
    public let snapshot: BoardSnapshot?
    /// False once the data is too old to call any estimate live.
    public let isFresh: Bool
    /// First Blue Line alert, if any.
    public let alert: String?
    public let mode: DisplayMode

    public init(date: Date, snapshot: BoardSnapshot?, isFresh: Bool, alert: String?, mode: DisplayMode) {
        self.date = date
        self.snapshot = snapshot
        self.isFresh = isFresh
        self.alert = alert
        self.mode = mode
    }

    /// Filled dot: a live estimate from recent data.
    public func isLive(_ arrival: Arrival) -> Bool { isFresh && arrival.isLive }

    /// Made-up times for the widget gallery and loading placeholder.
    public static func sample(now: Date, settings: RiderSettings = RiderSettings()) -> WidgetBoard {
        func arrivals(_ minutes: [Int], _ headsign: String) -> [Arrival] {
            minutes.map {
                Arrival(tripId: "sample-\(headsign)-\($0)", arrivalTime: now.addingTimeInterval(TimeInterval($0 * 60 + 20)),
                        headsign: headsign, source: .live)
            }
        }
        let data = StationArrivals(
            stationId: RiderSettings.defaultStationId, stationName: "UCSD Central Campus",
            generatedAt: now, source: .live,
            north: PlatformArrivals(stopId: "north", label: "To UTC", arrivals: arrivals([12, 27, 42, 57], "UTC")),
            south: PlatformArrivals(stopId: "south", label: "To Nobel", arrivals: arrivals([4, 19, 34, 49], "San Ysidro")))
        return WidgetBoard(
            date: now,
            snapshot: Board.snapshot(data, settings: settings, walkMinutes: 5, now: now, followingCount: WidgetPlan.followingCount),
            isFresh: true, alert: nil, mode: settings.displayMode)
    }
}

/// A widget timeline: boards to show and when to ask for new data.
public struct WidgetPlan: Equatable, Sendable {
    public static let refreshInterval: TimeInterval = 15 * 60
    public static let retryInterval: TimeInterval = 5 * 60
    /// Live estimates older than this are shown as scheduled (a little over one refresh).
    public static let freshFor: TimeInterval = 20 * 60
    public static let followingCount = 3

    public let boards: [WidgetBoard]
    public let refreshAt: Date

    /// One board now, one at every row change until the last known trolley, and one when the data
    /// stops being fresh. Covering every known trolley keeps the widget right if iOS refreshes late.
    public static func make(_ data: StationArrivals, settings: RiderSettings, alert: String? = nil,
                            now: Date, refreshAt: Date) -> WidgetPlan {
        let walk = RiderSettings.clampWalk(settings.walkMinutes)
        let last = Direction.allCases.compactMap { data.platform($0)?.arrivals.map(\.arrivalTime).max() }.max() ?? now
        let staleAt = data.generatedAt.addingTimeInterval(freshFor)
        var dates = Set(Board.transitionDates(data, rule: GoNowRule(walkMinutes: walk), after: now, until: last))
        dates.insert(now)
        if staleAt > now { dates.insert(staleAt) }
        let boards = dates.sorted().map { date in
            WidgetBoard(
                date: date,
                snapshot: Board.snapshot(data, settings: settings, walkMinutes: walk, now: date, followingCount: followingCount),
                isFresh: date < staleAt, alert: alert, mode: settings.displayMode)
        }
        return WidgetPlan(boards: boards, refreshAt: refreshAt)
    }

    /// Nothing to show; say so and retry soon.
    public static func unavailable(settings: RiderSettings, now: Date) -> WidgetPlan {
        WidgetPlan(boards: [WidgetBoard(date: now, snapshot: nil, isFresh: false, alert: nil, mode: settings.displayMode)],
                   refreshAt: now.addingTimeInterval(retryInterval))
    }
}

/// Fetches and plans a widget's timeline, falling back to the last good response for that station.
public struct WidgetLoader {
    /// Most the API allows: about two hours of trolleys each way.
    public static let arrivalsPerDirection = 10

    private let api: RushAPI
    private let cache: UserDefaults

    public init(api: RushAPI = RushAPI(), cache: UserDefaults = .standard) {
        self.api = api
        self.cache = cache
    }

    public func plan(settings: RiderSettings, now: Date) async -> WidgetPlan {
        let api = self.api
        let stationId = settings.stationId
        async let pendingAlerts = try? await api.alerts()
        do {
            let data = try await api.stationArrivals(stationId: stationId, limit: Self.arrivalsPerDirection)
            let alerts = await pendingAlerts
            save(data, stationId: stationId)
            return WidgetPlan.make(data, settings: settings, alert: alerts?.first?.header, now: now,
                                   refreshAt: now.addingTimeInterval(WidgetPlan.refreshInterval))
        } catch {
            guard let saved = load(stationId: stationId), Self.hasUpcoming(saved, now: now) else {
                return WidgetPlan.unavailable(settings: settings, now: now)
            }
            return WidgetPlan.make(saved, settings: settings, now: now,
                                   refreshAt: now.addingTimeInterval(WidgetPlan.retryInterval))
        }
    }

    static func hasUpcoming(_ data: StationArrivals, now: Date) -> Bool {
        Direction.allCases.contains { d in
            data.platform(d)?.arrivals.contains { $0.arrivalTime > now } ?? false
        }
    }

    private static func key(_ stationId: String) -> String { "rushsd.widgetArrivals.v1.\(stationId)" }

    private func save(_ data: StationArrivals, stationId: String) {
        if let body = try? RushJSON.encoder.encode(data) { cache.set(body, forKey: Self.key(stationId)) }
    }

    private func load(stationId: String) -> StationArrivals? {
        cache.data(forKey: Self.key(stationId)).flatMap { try? RushJSON.decoder.decode(StationArrivals.self, from: $0) }
    }
}
