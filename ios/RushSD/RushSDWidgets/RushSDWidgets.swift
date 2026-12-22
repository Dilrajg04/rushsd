import RushSDKit
import SwiftUI
import WidgetKit

@main
struct RushSDWidgets: WidgetBundle {
    var body: some Widget {
        TrolleyWidget()
    }
}

struct TrolleyWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TrolleyWidget", intent: BoardConfigurationIntent.self, provider: BoardProvider()) { entry in
            BoardWidgetView(board: entry.board)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Next Trolleys")
        .description("Both directions at your station, and when to go.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct BoardEntry: TimelineEntry {
    let board: WidgetBoard
    var date: Date { board.date }
}

/// Thin WidgetKit adapter; planning lives in RushSDKit (`WidgetLoader`, `WidgetPlan`).
struct BoardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BoardEntry {
        BoardEntry(board: .sample(now: .now))
    }

    func snapshot(for configuration: BoardConfigurationIntent, in context: Context) async -> BoardEntry {
        let now = Date.now
        if context.isPreview { return BoardEntry(board: .sample(now: now, settings: configuration.settings)) }
        let plan = await WidgetLoader().plan(settings: configuration.settings, now: now)
        return BoardEntry(board: plan.boards.first ?? .sample(now: now))
    }

    func timeline(for configuration: BoardConfigurationIntent, in context: Context) async -> Timeline<BoardEntry> {
        let plan = await WidgetLoader().plan(settings: configuration.settings, now: .now)
        return Timeline(entries: plan.boards.map { BoardEntry(board: $0) }, policy: .after(plan.refreshAt))
    }
}
