import RushSDKit
import SwiftUI

/// Live or scheduled, when it was updated, walk time in use, and any error.
struct StatusFooter: View {
    @Environment(RushStore.self) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let stale = store.isStale(at: context.date)
            let live = store.arrivals?.source == .live && !stale
            VStack(spacing: 6) {
                // With a live feed, single trolleys can still be schedule-only, so explain both dots.
                HStack(spacing: 6) {
                    if live {
                        LiveDot(isLive: true)
                        Text("Live")
                        LiveDot(isLive: false)
                            .padding(.leading, 8)
                        Text("Scheduled")
                    } else {
                        LiveDot(isLive: false)
                        Text("Scheduled times")
                    }
                }
                if let updated = store.lastUpdated {
                    Text("Updated \(updated, style: .relative) ago")
                }
                Text(store.isUsingLocationWalk
                     ? "Walk: \(store.walkMinutes) min from your location"
                     : "Walk: \(store.walkMinutes) min")
                if let error = store.lastError {
                    Text(error)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// First alert, tap to expand; count of any others.
struct AlertBanner: View {
    let alerts: [ServiceAlert]
    @State private var expanded = false

    var body: some View {
        if let first = alerts.first {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(first.header)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                    }
                    if expanded {
                        Text(first.description)
                            .font(.footnote)
                            .multilineTextAlignment(.leading)
                        if alerts.count > 1 {
                            Text("+\(alerts.count - 1) more alert\(alerts.count == 2 ? "" : "s")")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.primary, lineWidth: 1.5)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: expanded)
            .accessibilityHint(expanded ? "Collapse alert" : "Expand alert")
        }
    }
}
