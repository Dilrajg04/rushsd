import RushSDKit
import SwiftUI

/// Stations drawn as the line itself, UTC (north) at the top, Nobel Drive at the bottom.
struct StationPickerView: View {
    @Environment(RushStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picks = 0

    var body: some View {
        NavigationStack {
            Group {
                if store.stations.isEmpty {
                    ProgressView()
                        .task { await store.loadStations() }
                } else {
                    List {
                        Section {
                            ForEach(Array(store.stations.enumerated()), id: \.element.id) { index, station in
                                row(station, index: index)
                            }
                        } header: {
                            Label("Toward UTC", systemImage: "arrow.up")
                        } footer: {
                            Label("Toward Downtown and Nobel Drive", systemImage: "arrow.down")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: picks)
    }

    private func row(_ station: Station, index: Int) -> some View {
        let selected = station.id == store.settings.stationId
        return Button {
            picks += 1
            Task { await store.selectStation(station.id) }
            dismiss()
        } label: {
            HStack(spacing: 14) {
                RouteMarker(isFirst: index == 0, isLast: index == store.stations.count - 1, isSelected: selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name)
                        .font(.body.weight(selected ? .semibold : .regular))
                    Text(serves(station))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                }
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        .listRowSeparator(.hidden)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func serves(_ station: Station) -> String {
        switch (station.north != nil, station.south != nil) {
        case (true, true): return "Both directions"
        case (false, true): return "End of the line · southbound only"
        case (true, false): return "Northbound only"
        case (false, false): return "No service"
        }
    }
}

/// A segment of the line with a stop dot; filled for the chosen station.
private struct RouteMarker: View {
    let isFirst: Bool
    let isLast: Bool
    let isSelected: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle().frame(width: 2).opacity(isFirst ? 0 : 1)
                Rectangle().frame(width: 2).opacity(isLast ? 0 : 1)
            }
            Circle()
                .fill(isSelected ? Color.primary : Color(.secondarySystemGroupedBackground))
                .overlay(Circle().strokeBorder(Color.primary, lineWidth: 2))
                .frame(width: 14, height: 14)
        }
        .frame(width: 16)
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}
