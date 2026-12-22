import Foundation
import Observation

/// App state for RushSD: settings, stations, latest arrivals, refresh and errors.
/// Lives in RushSDKit (not the app target) so it is unit-tested with a fake transport.
/// Views read it; only its methods change it.
@MainActor
@Observable
public final class RushStore {
    // MARK: State

    public private(set) var settings: RiderSettings
    public private(set) var stations: [Station] = []
    public private(set) var stops: [Stop] = []
    /// Latest arrivals for `settings.stationId` (cached across launches).
    public private(set) var arrivals: StationArrivals?
    public private(set) var alerts: [ServiceAlert] = []
    /// When `arrivals` was last fetched successfully.
    public private(set) var lastUpdated: Date?
    /// Short, user-facing reason the last refresh failed; nil after a success.
    public private(set) var lastError: String? = nil
    /// Refreshes in flight. They may overlap (e.g. switching stations mid-refresh);
    /// results for a station that is no longer selected are discarded.
    private var inFlight = 0
    public var isRefreshing: Bool { inFlight > 0 }
    /// Walk estimate from the rider's location, when they opted in and we have a fix.
    public private(set) var locationWalkMinutes: Int? = nil

    /// Arrivals older than this are flagged as stale in the UI.
    public static let staleAfter: TimeInterval = 120
    public static let arrivalsPerDirection = 4

    // MARK: Dependencies

    @ObservationIgnored private let api: RushAPI
    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let cache: UserDefaults
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var lastLocation: Coordinate? = nil

    nonisolated static let arrivalsCacheKey = "rushsd.cachedArrivals.v1"

    public init(api: RushAPI = RushAPI(), defaults: UserDefaults = .standard, clock: @escaping () -> Date = Date.init) {
        let store = SettingsStore(defaults: defaults)
        let loaded = store.load()
        let cached = Self.loadCachedArrivals(from: defaults, stationId: loaded.stationId)
        self.api = api
        self.settingsStore = store
        self.cache = defaults
        self.clock = clock
        self.settings = loaded
        self.arrivals = cached
        self.lastUpdated = cached?.generatedAt
    }

    // MARK: Derived

    public var currentStation: Station? {
        stations.first { $0.id == settings.stationId }
    }

    /// Station name even before `stations` has loaded (from cached arrivals).
    public var stationName: String {
        currentStation?.name ?? arrivals?.stationName ?? "UCSD Central Campus"
    }

    public var walkMinutes: Int {
        settings.effectiveWalkMinutes(locationEstimate: locationWalkMinutes)
    }

    public var isUsingLocationWalk: Bool {
        settings.useLocation && locationWalkMinutes != nil
    }

    /// What the home screen shows at `date`; nil until arrivals for this station exist.
    public func snapshot(at date: Date) -> BoardSnapshot? {
        guard let arrivals, arrivals.stationId == settings.stationId else { return nil }
        return Board.snapshot(arrivals, settings: settings, walkMinutes: walkMinutes, now: date)
    }

    public func isStale(at date: Date) -> Bool {
        guard let lastUpdated else { return true }
        return date.timeIntervalSince(lastUpdated) > Self.staleAfter
    }

    // MARK: Actions

    /// Stations and platform coordinates. Safe to call repeatedly; failures are non-fatal.
    public func loadStations() async {
        do {
            let r = try await api.stations()
            stations = r.stations
            let ids = Set(r.stations.map(\.id))
            if !ids.contains(settings.stationId), let first = r.stations.first {
                let fallback = ids.contains(r.defaultStationId) ? r.defaultStationId : first.id
                updateSettings { s in s.stationId = fallback }
            }
        } catch {
            lastError = lastError ?? Self.describe(error)
        }
        if let s = try? await api.stops() {
            stops = s
            recomputeLocationWalk()
        }
    }

    /// Fetch arrivals (and alerts) for the current station. Keeps the previous data on failure.
    public func refresh() async {
        inFlight += 1
        defer { inFlight -= 1 }
        let stationId = settings.stationId
        do {
            let r = try await api.stationArrivals(stationId: stationId, limit: Self.arrivalsPerDirection)
            guard r.stationId == settings.stationId else { return } // station changed mid-flight
            arrivals = r
            lastUpdated = clock()
            lastError = nil
            saveCachedArrivals(r)
        } catch {
            lastError = Self.describe(error)
        }
        if let a = try? await api.alerts() { alerts = a }
    }

    public func selectStation(_ id: String) async {
        guard id != settings.stationId else { return }
        updateSettings { s in s.stationId = id }
        arrivals = nil
        lastUpdated = nil
        recomputeLocationWalk()
        await refresh()
    }

    /// Change settings and persist them.
    public func updateSettings(_ change: (inout RiderSettings) -> Void) {
        var s = settings
        change(&s)
        s.walkMinutes = RiderSettings.clampWalk(s.walkMinutes)
        guard s != settings else { return }
        settings = s
        settingsStore.save(s)
        if !s.useLocation { locationWalkMinutes = nil } else { recomputeLocationWalk() }
    }

    /// Feed the rider's position (nil when unavailable). Computed on device; never sent anywhere.
    public func updateLocation(_ coordinate: Coordinate?) {
        lastLocation = coordinate
        recomputeLocationWalk()
    }

    // MARK: Private

    private func recomputeLocationWalk() {
        guard settings.useLocation, let here = lastLocation, let station = currentStation else {
            locationWalkMinutes = nil
            return
        }
        let byId = Dictionary(stops.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let platforms = [station.north, station.south].compactMap { $0 }.compactMap { byId[$0.stopId]?.coordinate }
        locationWalkMinutes = platforms.map { WalkEstimate.minutes(from: here, to: $0) }.min()
    }

    private func saveCachedArrivals(_ r: StationArrivals) {
        if let data = try? RushJSON.encoder.encode(r) { cache.set(data, forKey: Self.arrivalsCacheKey) }
    }

    nonisolated static func loadCachedArrivals(from defaults: UserDefaults, stationId: String) -> StationArrivals? {
        guard let data = defaults.data(forKey: arrivalsCacheKey),
              let r = try? RushJSON.decoder.decode(StationArrivals.self, from: data),
              r.stationId == stationId else { return nil }
        return r
    }

    nonisolated static func describe(_ error: Error) -> String {
        if let e = error as? RushAPIError {
            switch e {
            case .http(let status, _) where status >= 500: return "RushSD is having trouble. Showing the last times we have."
            case .http: return "Couldn't load this station."
            case .decoding: return "Got an unexpected response. Try updating the app."
            case .invalidURL: return "Couldn't refresh. Showing the last times we have."
            }
        }
        if error is URLError { return "You're offline. Showing the last times we have." }
        return "Couldn't refresh. Showing the last times we have."
    }
}
