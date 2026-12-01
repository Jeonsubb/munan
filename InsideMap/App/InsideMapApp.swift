import SwiftData
import SwiftUI

@main
struct InsideMapApp: App {
    @State private var environment = AppEnvironment()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        let environment = environment
        WindowGroup {
            RootView()
                .fontDesign(.rounded)
                .environment(environment)
                .environment(\.forceOpaqueSurfaces, environment.launch.forceOpaqueSurfaces)
                .modelContainer(environment.container)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { TicketWatcher.scheduleBackgroundCheck() }
        }
        .backgroundTask(.appRefresh(TicketWatcher.backgroundTaskID)) {
            await environment.checkNewPerformances(forceRefresh: true)
            await MainActor.run { TicketWatcher.scheduleBackgroundCheck() }
        }
    }
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var selection: AppTab = .home

    var body: some View {
        if let id = environment.launch.initialRoute.flatMap({ $0.hasPrefix("performance:") ? String($0.dropFirst("performance:".count)) : nil }) {
            NavigationStack {
                PerformanceLoader(performanceID: id)
                    .navigationDestination(for: VenueRoute.self) { $0.destination }
            }
        } else if let route = Self.route(from: environment.launch.initialRoute) {
            NavigationStack {
                route.destination
                    .navigationDestination(for: VenueRoute.self) { $0.destination }
            }
        } else {
            tabs
        }
    }

    private static func route(from text: String?) -> VenueRoute? {
        guard let parts = text?.split(separator: ":").map(String.init), parts.count >= 2 else { return nil }
        switch parts[0] {
        case "hub": return .hub(parts[1])
        case "seatView": return .seatView(parts[1])
        case "route": return .route(parts[1])
        case "facilities": return .facilities(parts[1])
        case "evacuation": return .evacuation(parts[1])
        case "planner": return .planner(parts[1])
        case "parking": return .parking(parts[1])
        case "reports": return .reports(parts[1])
        case "ask": return .ask(parts[1])
        default: return nil
        }
    }

    private var tabs: some View {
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
        .sheet(item: Binding(get: { environment.openedPerformance }, set: { environment.openedPerformance = $0 })) { performance in
            NavigationStack {
                PerformanceDetailView(performance: performance)
                    .navigationDestination(for: VenueRoute.self) { $0.destination }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("닫기") { environment.openedPerformance = nil } }
                    }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !environment.hasChosenMobility }, set: { if !$0 { environment.hasChosenMobility = true } })) {
            GuideView()
                .interactiveDismissDisabled()
        }
        .onAppear {
            switch environment.launch.initialTab {
            case "venues": selection = .venues
            case "parking": selection = .parking
            case "reports": selection = .reports
            case "settings": selection = .settings
            default: break
            }
        }
    }
}

/// 공연 id로 공연 상세를 바로 여는 화면(화면 점검용 실행 인자에서 쓴다).
private struct PerformanceLoader: View {
    @Environment(AppEnvironment.self) private var environment
    var performanceID: String
    @State private var performance: Performance?

    var body: some View {
        Group {
            if let performance { PerformanceDetailView(performance: performance) } else { ProgressView() }
        }
        .task {
            let loaded = await environment.performances.performances(language: .current, forceRefresh: false)
            performance = loaded.value.first { $0.id == performanceID }
        }
    }
}

enum AppTab: Hashable {
    case home, venues, parking, reports, settings
}
