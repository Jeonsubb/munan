import SwiftData
import SwiftUI

@main
struct InsideMapApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .environment(\.forceOpaqueSurfaces, environment.launch.forceOpaqueSurfaces)
                .modelContainer(environment.container)
        }
    }
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var selection: AppTab = .home

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("공연", systemImage: "music.mic") }
                .tag(AppTab.home)
            VenueListView()
                .tabItem { Label("공연장", systemImage: "building.columns") }
                .tag(AppTab.venues)
            NavigationStack { ParkingView(targetVenueID: nil) }
                .tabItem { Label("주차", systemImage: "parkingsign.circle") }
                .tag(AppTab.parking)
            NavigationStack { ReportListView(venueID: nil) }
                .tabItem { Label("제보", systemImage: "exclamationmark.bubble") }
                .tag(AppTab.reports)
            NavigationStack { SettingsView() }
                .tabItem { Label("설정", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .sheet(isPresented: Binding(get: { !environment.hasChosenMobility }, set: { if !$0 { environment.hasChosenMobility = true } })) {
            MobilityOnboardingView()
                .interactiveDismissDisabled()
        }
    }
}

enum AppTab: Hashable {
    case home, venues, parking, reports, settings
}
