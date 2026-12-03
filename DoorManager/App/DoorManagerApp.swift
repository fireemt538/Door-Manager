import SwiftUI

@main
struct DoorManagerApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environmentObject(store)
                .preferredColorScheme(store.darkModeEnabled ? .dark : .light)
        }
    }
}
