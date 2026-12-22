import RushSDKit
import SwiftUI
import WidgetKit

struct BoardWidgetView: View {
    let board: WidgetBoard
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = board.snapshot {
            switch family {
            case .accessoryRectangular:
                LockScreenBoard(board: board, snapshot: snapshot)
            case .systemMedium:
                ColumnsBoard(board: board, snapshot: snapshot, isLarge: false)
            case .systemLarge:
                ColumnsBoard(board: board, snapshot: snapshot, isLarge: true)
            default:
                SmallBoard(board: board, snapshot: snapshot)
            }
        } else {
            VStack(spacing: 4) {
                Image(systemName: "tram.fill")
                Text("Can't load times")
                    .font(.caption.weight(.semibold))
                Text("Trying again soon")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: Layouts

/// Station name, then one row per direction.
private struct SmallBoard: View {
    let board: WidgetBoard
    let snapshot: BoardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(snapshot.stationName)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
            ForEach(Direction.allCases, id: \.self) { direction in
                SmallRow(board: board, direction: direction, row: snapshot.row(direction))
            }
        }
        .padding(10)
    }
}

private struct SmallRow: View {
    let board: WidgetBoard
    let direction: Direction
    let row: DirectionRow?

    private var goNow: Bool { row?.state == .goNow }

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                DirectionLabel(direction: direction, row: row)
                    .font(.caption.weight(.semibold))
                if let next = row?.next {
                    if goNow {
                        Text("Go now").font(.caption2.weight(.bold))
                    } else {
                        HStack(spacing: 3) {
                            LiveDot(isLive: board.isLive(next))
                            Text(board.isLive(next) ? "Live" : "Sched.")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let next = row?.next {
                ArrivalTime(date: next.arrivalTime, mode: board.mode, alignment: .trailing)
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .frame(width: 66, alignment: .trailing)
            } else {
                Text(row == nil ? "End of line" : "None soon")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .goNowStyle(goNow, cornerRadius: 14, plainFill: false)
        .rowAccessibility(direction: direction, row: row, board: board)
    }
}

/// Medium and large: one card per direction, side by side. Large adds the graphic, headsigns and a longer list.
private struct ColumnsBoard: View {
    let board: WidgetBoard
    let snapshot: BoardSnapshot
    let isLarge: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: isLarge ? 10 : 6) {
            HStack(spacing: 6) {
                Text(snapshot.stationName)
                    .font(isLarge ? .headline : .caption.weight(.semibold))
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if !isLarge, let alert = board.alert {
                    Label(alert, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.medium))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 4)

            if isLarge {
                // Reserved for the trolley graphic.
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
                    .frame(height: 60)
                    .overlay { Image(systemName: "tram.fill").font(.title2).foregroundStyle(.secondary) }
                    .accessibilityHidden(true)
            }

            HStack(spacing: 8) {
                ForEach(Direction.allCases, id: \.self) { direction in
                    ColumnCard(board: board, direction: direction, row: snapshot.row(direction), isLarge: isLarge)
                }
            }

            if isLarge, let alert = board.alert {
                Label(alert, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }
        }
        .padding(isLarge ? 14 : 11)
    }
}

private struct ColumnCard: View {
    let board: WidgetBoard
    let direction: Direction
    let row: DirectionRow?
    let isLarge: Bool

    private var goNow: Bool { row?.state == .goNow }

    private var caption: String {
        if goNow { return "Go now" }
        return board.mode == .countdown ? "Rush to the trolley in" : "Next trolley at"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                DirectionLabel(direction: direction, row: row)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if let next = row?.next { LiveDot(isLive: board.isLive(next)) }
            }
            if let row, let next = row.next {
                Text(caption)
                    .font(.caption2.weight(goNow ? .bold : .medium))
                    .foregroundStyle(goNow ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                ArrivalTime(date: next.arrivalTime, mode: board.mode, alignment: .leading)
                    .font(.system(size: isLarge ? 34 : 28, weight: .semibold, design: .rounded))
                if isLarge {
                    Text(next.headsign)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    ForEach(row.following) { arrival in
                        HStack(spacing: 6) {
                            LiveDot(isLive: board.isLive(arrival))
                            Text(RushFormat.clockText(arrival.arrivalTime)).monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                } else if !row.following.isEmpty {
                    // Clock times: "18 min" would go stale between widget updates.
                    Text(row.following.prefix(2).map { RushFormat.clockText($0.arrivalTime) }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } else {
                Text(row == nil ? "End of the line" : "No trolleys soon")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(isLarge ? 12 : 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .goNowStyle(goNow, cornerRadius: 16, plainFill: true)
        .rowAccessibility(direction: direction, row: row, board: board)
    }
}

/// Two compact rows under the Lock Screen clock.
private struct LockScreenBoard: View {
    let board: WidgetBoard
    let snapshot: BoardSnapshot

    var body: some View {
        VStack(spacing: 4) {
            ForEach(Direction.allCases, id: \.self) { direction in
                let row = snapshot.row(direction)
                HStack(spacing: 4) {
                    DirectionLabel(direction: direction, row: row)
                        .font(.headline)
                    if row?.state == .goNow { Image(systemName: "figure.walk").font(.headline) }
                    Spacer(minLength: 0)
                    if let next = row?.next {
                        ArrivalTime(date: next.arrivalTime, mode: board.mode, alignment: .trailing)
                            .font(.system(.title3, design: .rounded).weight(.semibold))
                            .frame(width: 74, alignment: .trailing)
                    } else {
                        Text(row == nil ? "End of line" : "None soon").font(.caption)
                    }
                }
                .rowAccessibility(direction: direction, row: row, board: board)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: Pieces

private struct DirectionLabel: View {
    let direction: Direction
    let row: DirectionRow?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: direction == .north ? "arrow.up" : "arrow.down")
            Text(row?.label ?? (direction == .north ? "North" : "South"))
        }
        .lineLimit(1)
    }
}

/// Countdown that ticks without a widget refresh, or the clock time.
private struct ArrivalTime: View {
    let date: Date
    let mode: DisplayMode
    let alignment: TextAlignment

    var body: some View {
        Group {
            if mode == .countdown {
                Text(date, style: .timer)
            } else {
                Text(RushFormat.clockText(date))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(alignment)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// Filled = live estimate, hollow = schedule.
private struct LiveDot: View {
    let isLive: Bool

    var body: some View {
        ZStack {
            Circle().strokeBorder(lineWidth: 1.2)
            if isLive { Circle() }
        }
        .frame(width: 7, height: 7)
    }
}

/// Inverts the row for "go now". Tinted and clear Home Screens flatten colors, which would hide
/// inverted text, so those get a heavy outline instead.
private struct GoNowStyle: ViewModifier {
    let isOn: Bool
    let cornerRadius: CGFloat
    let plainFill: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if renderingMode == .fullColor {
            content
                .foregroundStyle(isOn ? Color(.systemBackground) : Color.primary)
                .background(shape.fill(isOn ? Color.primary : (plainFill ? Color(.secondarySystemBackground) : Color.clear)))
        } else {
            content.overlay(shape.strokeBorder(Color.primary, lineWidth: isOn ? 2 : 0))
        }
    }
}

private extension View {
    func goNowStyle(_ isOn: Bool, cornerRadius: CGFloat, plainFill: Bool) -> some View {
        modifier(GoNowStyle(isOn: isOn, cornerRadius: cornerRadius, plainFill: plainFill))
    }

    /// Speaks the clock time: a spoken countdown would go stale between updates.
    func rowAccessibility(direction: Direction, row: DirectionRow?, board: WidgetBoard) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(direction: direction, row: row, board: board))
    }

    private func accessibilityText(direction: Direction, row: DirectionRow?, board: WidgetBoard) -> String {
        let heading = direction == .north ? "Northbound" : "Southbound"
        guard let row else { return "\(heading): end of the line" }
        guard let next = row.next else { return "\(heading), \(row.label): no trolleys soon" }
        let source = board.isLive(next) ? "live" : "scheduled"
        let urgency = row.state == .goNow ? ". Go now." : ""
        return "\(heading), \(row.label): trolley to \(next.headsign) at \(RushFormat.clockText(next.arrivalTime)), \(source)\(urgency)"
    }
}
