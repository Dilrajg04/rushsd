import Foundation

/// How urgent a direction's row is, given the rider's walk time (docs/SPEC.md).
public enum RowState: String, Equatable, Sendable {
    /// More than walk + buffer minutes away.
    case plain
    /// Leave now: between half the walk and walk + buffer minutes away.
    case goNow
    /// Can't make it even running; the row moves on to the next trolley.
    case tooLate
}

public struct GoNowRule: Equatable, Sendable {
    public let walkMinutes: Int
    public let bufferMinutes: Int

    public init(walkMinutes: Int, bufferMinutes: Int = 2) {
        self.walkMinutes = RiderSettings.clampWalk(walkMinutes)
        self.bufferMinutes = max(0, bufferMinutes)
    }

    /// ceil(walk / 2): below this many minutes, the trolley can't be caught.
    public var cutoffMinutes: Int { (walkMinutes + 1) / 2 }

    /// Seconds before arrival when the row turns into "go now".
    public var goNowLead: TimeInterval { TimeInterval((walkMinutes + bufferMinutes) * 60) }

    /// Seconds before arrival when the trolley becomes uncatchable.
    public var tooLateLead: TimeInterval { TimeInterval(cutoffMinutes * 60) }

    public func state(arrival: Date, now: Date) -> RowState {
        let t = arrival.timeIntervalSince(now)
        if t < tooLateLead { return .tooLate }
        if t <= goNowLead { return .goNow }
        return .plain
    }
}
