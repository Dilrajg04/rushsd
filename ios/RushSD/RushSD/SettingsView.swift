import RushSDKit
import SwiftUI

struct SettingsView: View {
    @Environment(RushStore.self) private var store
    @Environment(LocationProvider.self) private var location
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Station") {
                    Button { showPicker = true } label: {
                        LabeledContent("Home station", value: store.stationName)
                    }
                    .foregroundStyle(.primary)
                }

                Section {
                    LabeledContent {
                        TextField("UTC", text: binding(\.northLabel)).multilineTextAlignment(.trailing)
                    } label: {
                        Label("Northbound", systemImage: "arrow.up")
                    }
                    LabeledContent {
                        TextField("Nobel", text: binding(\.southLabel)).multilineTextAlignment(.trailing)
                    } label: {
                        Label("Southbound", systemImage: "arrow.down")
                    }
                } header: {
                    Text("Direction labels")
                } footer: {
                    Text("Shown next to each countdown. Every southbound trolley stops at Nobel Drive.")
                }

                Section("Display") {
                    Picker("Show", selection: binding(\.displayMode)) {
                        Text("Countdown").tag(DisplayMode.countdown)
                        Text("Arrival time").tag(DisplayMode.clock)
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Stepper(value: binding(\.walkMinutes), in: RiderSettings.walkRange) {
                        LabeledContent("Walk to the platform", value: "\(store.settings.walkMinutes) min")
                    }
                    Toggle("Use my location", isOn: binding(\.useLocation))
                    if store.settings.useLocation {
                        if location.isDenied {
                            Button("Allow location in Settings") {
                                if let url = URL(string: "app-settings:") { openURL(url) }
                            }
                        } else if let minutes = store.locationWalkMinutes {
                            LabeledContent("From where you are", value: "\(minutes) min")
                        } else {
                            LabeledContent("From where you are", value: "Finding you…")
                        }
                    }
                } header: {
                    Text("Go now")
                } footer: {
                    Text("A direction turns black when it's time to leave: from your walk plus 2 minutes, until it's too close to catch. With location on, your walk is estimated on this iPhone. Your location never leaves it.")
                }

                Section("About") {
                    LabeledContent("Times from", value: "San Diego MTS")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showPicker) { StationPickerView() }
        }
        .sensoryFeedback(.selection, trigger: store.settings.displayMode)
        .sensoryFeedback(.selection, trigger: store.settings.walkMinutes)
        .sensoryFeedback(.impact(weight: .light), trigger: store.settings.useLocation)
    }

    /// Two-way binding into RiderSettings that saves through the store.
    private func binding<Value>(_ keyPath: WritableKeyPath<RiderSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in store.updateSettings { $0[keyPath: keyPath] = newValue } }
        )
    }
}
