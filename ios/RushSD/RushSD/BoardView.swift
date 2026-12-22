import RushSDKit
import SwiftUI

/// Two direction cards side by side. Re-rendered every second by a TimelineView,
/// so go-now and too-late transitions happen on time.
struct BoardView: View {
    let snapshot: BoardSnapshot?
    let northLabel: String
    let southLabel: String
    let isLoading: Bool
    let mode: DisplayMode
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            card(.north, label: northLabel, row: snapshot?.north)
            card(.south, label: southLabel, row: snapshot?.south)
        }
        // A firm tap the moment either direction turns "go now".
        .sensoryFeedback(trigger: snapshot?.anyGoNow ?? false) { old, new in
            new && !old ? SensoryFeedback.impact(weight: .heavy) : nil
        }
    }

    private func card(_ direction: Direction, label: String, row: DirectionRow?) -> some View {
        DirectionCard(
            direction: direction,
            label: label,
            row: row,
            isServed: snapshot == nil || row != nil,
            isLoading: isLoading,
            mode: mode,
            now: now
        )
    }
}

struct DirectionCard: View {
    let direction: Direction
    let label: String
    let row: DirectionRow?
    /// False where the station has no platform this way (UTC northbound).
    let isServed: Bool
    let isLoading: Bool
    let mode: DisplayMode
    let now: Date

    private var goNow: Bool { row?.state == .goNow }

    private var displayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        return direction == .north ? "UTC" : "Nobel"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: direction == .north ? "arrow.up" : "arrow.down")
                    .font(.subheadline.weight(.bold))
                Text(displayLabel)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let next = row?.next {
                    LiveDot(isLive: next.isLive)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .foregroundStyle(goNow ? Color(.systemBackground) : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(goNow ? Color.primary : Color(.secondarySystemBackground))
        )
        .animation(.snappy, value: goNow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private var content: some View {
        if !isServed {
            Spacer(minLength: 0)
            Text("End of the line")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else if let row, let next = row.next {
            Text(goNow ? "Go now" : (mode == .countdown ? "Rush to the trolley in" : "Next trolley at"))
                .font(goNow ? Font.subheadline.weight(.bold) : Font.caption.weight(.medium))
                .foregroundStyle(goNow ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
            primaryTime(next.arrivalTime)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(next.headsign)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
            if !row.following.isEmpty {
                Text(row.following.map { RushFormat.text($0.arrivalTime, mode: mode, now: now) }.joined(separator: "  ·  "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        } else if isLoading {
            Spacer(minLength: 0)
            ProgressView()
                .tint(.secondary)
        } else {
            Spacer(minLength: 0)
            Text("No trolleys soon")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func primaryTime(_ date: Date) -> some View {
        if mode == .countdown {
            Text(date, style: .timer)
        } else {
            Text(RushFormat.clockText(date))
        }
    }

    private var accessibilityText: String {
        let heading = self.direction == .north ? "Northbound" : "Southbound"
        guard isServed else { return "\(heading), \(displayLabel): end of the line" }
        guard let next = row?.next else { return "\(heading), \(displayLabel): no trolleys soon" }
        let minutes = RushFormat.minutesUntil(next.arrivalTime, from: now)
        let when = minutes == 0 ? "arriving now" : "in \(minutes) minute\(minutes == 1 ? "" : "s")"
        let source = next.isLive ? "live" : "scheduled"
        let urgency = goNow ? ". Go now." : ""
        return "\(heading), \(displayLabel): trolley to \(next.headsign) \(when), \(source)\(urgency)"
    }
}

/// Filled = live estimate, hollow = schedule.
struct LiveDot: View {
    let isLive: Bool

    var body: some View {
        Circle()
            .strokeBorder(lineWidth: 1.5)
            .background(Circle().fill(isLive ? AnyShapeStyle(.foreground) : AnyShapeStyle(.clear)))
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}
