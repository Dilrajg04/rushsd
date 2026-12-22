import RushSDKit
import SwiftUI
import WidgetKit

/// The one screen: two directions side by side, refreshed every 30 s while open.
struct HomeView: View {
    @Environment(RushStore.self) private var store
    @Environment(LocationProvider.self) private var location
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPicker = false
    @State private var showSettings = false
    @State private var pulledToRefresh = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    TrolleyGraphicSlot()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        BoardView(
                            snapshot: store.snapshot(at: context.date),
                            northLabel: store.settings.northLabel,
                            southLabel: store.settings.southLabel,
                            isLoading: store.arrivals == nil,
                            mode: store.settings.displayMode,
                            now: context.date
                        )
                    }
                    if !store.alerts.isEmpty {
                        AlertBanner(alerts: store.alerts)
                    }
                    StatusFooter()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .refreshable {
                await store.refresh()
                pulledToRefresh += 1
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button { showPicker = true } label: {
                        HStack(spacing: 4) {
                            Text(store.stationName).font(.headline)
                            Image(systemName: "chevron.down").font(.caption.weight(.bold))
                        }
                    }
                    .accessibilityHint("Choose a station")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showPicker) { StationPickerView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .tint(.primary)
        .sensoryFeedback(.impact(weight: .light), trigger: pulledToRefresh)
        .task(id: scenePhase) { await refreshLoop() }
        .onChange(of: scenePhase) { _, phase in
            // Leaving for the Home Screen: have the widgets there fetch fresh times.
            if phase == .background { WidgetCenter.shared.reloadAllTimelines() }
        }
        .onChange(of: location.coordinate) { _, coordinate in
            store.updateLocation(coordinate)
        }
        .onChange(of: store.settings.useLocation) { _, isOn in
            if isOn { location.requestIfNeeded() } else { location.stop() }
        }
    }

    /// Runs while the app is in the foreground; cancelled automatically when it leaves.
    private func refreshLoop() async {
        guard scenePhase == .active else {
            location.stop()
            return
        }
        if store.settings.useLocation { location.start() }
        if store.stations.isEmpty { await store.loadStations() }
        while !Task.isCancelled {
            await store.refresh()
            try? await Task.sleep(for: .seconds(30))
        }
    }
}

/// Reserved space for the trolley graphic (coming later). Keeps the layout final today.
struct TrolleyGraphicSlot: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color(.secondarySystemBackground))
            .frame(height: 110)
            .overlay {
                Image(systemName: "tram.fill")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    HomeView()
        .environment(RushStore())
        .environment(LocationProvider())
}
