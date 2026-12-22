import RushSDKit
import SwiftUI

@main
struct RushSDApp: App {
    @State private var store = RushStore()
    @State private var location = LocationProvider()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(store)
                .environment(location)
        }
    }
}
