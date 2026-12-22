import Foundation

/// One direction's row on a widget or the app's home screen.
public struct DirectionRow: Equatable, Sendable {
    public let direction: Direction
    /// The rider's label, e.g. "UTC" or "Nobel".
    public let label: String
    /// First trolley the rider can still catch; nil when none is coming soon.
    public let next: Arrival?
    /// `.plain` or `.goNow` (never `.tooLate`: those are skipped).
    public let state: RowState
    /// Catchable trolleys after `next`.
    public let following: [Arrival]
}

/// Everything a widget entry needs at one moment.
public struct BoardSnapshot: Equatable, Sendable {
    public let date: Date
    public let stationName: String
    /// True when the backend used the live feed for this data.
    public let isLive: Bool
    /// nil where the station has no platform in that direction (UTC northbound).
    public let north: DirectionRow?
    public let south: DirectionRow?

    public func row(_ direction: Direction) -> DirectionRow? {
        direction == .north ? north : south
    }

    /// True when any row says "go now" (handy for the Lock Screen and haptics).
    public var anyGoNow: Bool { [north, south].contains { $0?.state == .goNow } }
}

public enum Board {
    public static func row(direction: Direction, label: String, arrivals: [Arrival],
                           now: Date, rule: GoNowRule, followingCount: Int = 2) -> DirectionRow {
        let catchable = arrivals
            .sorted { $0.arrivalTime < $1.arrivalTime }
            .filter { rule.state(arrival: $0.arrivalTime, now: now) != .tooLate }
        let next = catchable.first
        return DirectionRow(
            direction: direction,
            label: label,
            next: next,
            state: next.map { rule.state(arrival: $0.arrivalTime, now: now) } ?? .plain,
            following: Array(catchable.dropFirst().prefix(max(0, followingCount)))
        )
    }

    public static func snapshot(_ data: StationArrivals, settings: RiderSettings, walkMinutes: Int,
                                now: Date, followingCount: Int = 2) -> BoardSnapshot {
        let rule = GoNowRule(walkMinutes: walkMinutes)
        func make(_ d: Direction) -> DirectionRow? {
            data.platform(d).map {
                Board.row(direction: d, label: settings.label(d), arrivals: $0.arrivals,
                    now: now, rule: rule, followingCount: followingCount)
            }
        }
        return BoardSnapshot(date: now, stationName: data.stationName, isLive: data.source == .live,
                             north: make(.north), south: make(.south))
    }

    /// Moments when some row changes: a trolley turns "go now" or becomes uncatchable.
    /// The widget cannot run code between refreshes, so each becomes a timeline entry.
    /// A trolley is still catchable exactly at `tooLateLead`, so that entry lands one second later;
    /// on the boundary itself the row would keep the old trolley until the next transition.
    public static func transitionDates(_ data: StationArrivals, rule: GoNowRule,
                                       after now: Date, until end: Date) -> [Date] {
        let arrivals = Direction.allCases.flatMap { data.platform($0)?.arrivals ?? [] }
        let dates = arrivals.flatMap { a in
            [a.arrivalTime.addingTimeInterval(-rule.goNowLead),
             a.arrivalTime.addingTimeInterval(-rule.tooLateLead + 1)]
        }
        return Array(Set(dates.filter { $0 > now && $0 <= end })).sorted()
    }

    /// Widget timeline: a snapshot now, then one at every transition within `horizon`.
    public static func timeline(_ data: StationArrivals, settings: RiderSettings, walkMinutes: Int,
                                now: Date, horizon: TimeInterval = 3600, maxEntries: Int = 60,
                                followingCount: Int = 2) -> [BoardSnapshot] {
        let rule = GoNowRule(walkMinutes: walkMinutes)
        let dates = [now] + Board.transitionDates(data, rule: rule, after: now, until: now.addingTimeInterval(horizon))
        return dates.prefix(max(1, maxEntries)).map {
            Board.snapshot(data, settings: settings, walkMinutes: walkMinutes, now: $0, followingCount: followingCount)
        }
    }
}
