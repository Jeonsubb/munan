import Foundation
import SwiftData
import SwiftUI
import UIKit

/// 앱 전체가 공유하는 의존성 묶음.
@MainActor
@Observable
final class AppEnvironment {
    let config: AppConfig
    let container: ModelContainer
    let venues: any VenueRepository
    let performances: any PerformanceRepository
    let parking: any ParkingRepository
    let reports: any ReportStore
    let notifications: NotificationScheduler
    let shared: SharedStore
    let launch: LaunchOptions
    let tickets: TicketWatcher
    /// 알림을 눌러 열어야 하는 공연
    var openedPerformance: Performance?

    var mobility: MobilityType {
        didSet { UserDefaults.standard.set(mobility.rawValue, forKey: Self.mobilityKey) }
    }

    /// 이동 유형을 한 번이라도 고른 적이 있는지. 처음 실행하면 선택 화면을 먼저 보여 준다.
    var hasChosenMobility: Bool {
        didSet { UserDefaults.standard.set(hasChosenMobility, forKey: Self.chosenKey) }
    }

    private static let mobilityKey = "mobilityType"
    private static let chosenKey = "hasChosenMobility"

    init(config: AppConfig = .current, launch: LaunchOptions = .current) {
        self.config = config
        self.launch = launch
        if launch.resetState {
            if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
        }
        let container = AppStorageSchema.makeContainer(inMemory: launch.inMemoryStore)
        self.container = container
        let effectiveConfig = launch.forceSampleData ? AppConfig() : config
        let cache = launch.forceSampleData ? nil : CacheStore(container: container)
        let venueRepository = BundleVenueRepository()
        venues = venueRepository
        let performanceRepository = DefaultPerformanceRepository(config: effectiveConfig, cache: cache, venues: venueRepository.venues)
        let watcher = TicketWatcher(includePast: launch.simulateNewTicket)
        if launch.simulateNewTicket {
            performanceRepository.holdBackUntilRefreshID = "en-B046-8006"
            performanceRepository.canReleaseHoldBack = { !watcher.followed.isEmpty }
        }
        performances = performanceRepository
        tickets = watcher
        parking = DefaultParkingRepository(config: effectiveConfig, cache: cache)
        reports = ReportStoreFactory.make(config: effectiveConfig, container: container)
        notifications = NotificationScheduler()
        shared = SharedStore(appGroupID: config.appGroupID)
        mobility = UserDefaults.standard.string(forKey: Self.mobilityKey).flatMap(MobilityType.init(rawValue:)) ?? .manualWheelchair
        hasChosenMobility = launch.skipOnboarding || UserDefaults.standard.bool(forKey: Self.chosenKey)
        notifications.onOpen = { [weak self] id, booking in
            Task { await self?.handleNotification(performanceID: id, bookingURL: booking) }
        }
        if let raw = launch.initialRoute.flatMap({ $0.split(separator: ":").count > 2 ? String($0.split(separator: ":")[2]) : nil }),
           let type = MobilityType(rawValue: raw) {
            mobility = type
        }
    }

    /// 공연 목록을 새로 받아 관심 공연장의 새 공연을 알린다(앱으로 돌아올 때와 백그라운드 새로 고침에서 부른다).
    func checkNewPerformances(forceRefresh: Bool) async {
        let loaded = await performances.performances(language: .current, forceRefresh: forceRefresh)
        await tickets.check(loaded.value) { self.venue($0)?.name.text() }
    }

    func handleNotification(performanceID: String, bookingURL: String?) async {
        let loaded = await performances.performances(language: .current, forceRefresh: false)
        guard let performance = loaded.value.first(where: { $0.id == performanceID }) else { return }
        openedPerformance = performance
        if let bookingURL, let url = URL(string: bookingURL) { await UIApplication.shared.open(url) }
    }

    func venue(_ id: String?) -> Venue? {
        guard let id else { return nil }
        return venues.venues.first { $0.id == id }
    }
}

/// 실행 인자. UI 테스트와 시연 영상 녹화에서 상태를 고정하는 데 쓴다.
struct LaunchOptions: Sendable {
    var inMemoryStore = false
    var resetState = false
    var forceSampleData = false
    var forceOpaqueSurfaces = false
    var skipOnboarding = false
    /// 공연 하나를 첫 조회에서 빼 두었다가 새로 고침 때 나타나게 한다(새 공연 알림 시험용).
    var simulateNewTicket = false
    /// "-UITestRoute seatView:kspo_dome"처럼 지정하면 해당 화면을 바로 연다(화면 점검용).
    var initialRoute: String?
    var initialTab: String?

    static var current: LaunchOptions {
        let arguments = ProcessInfo.processInfo.arguments
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        return LaunchOptions(inMemoryStore: arguments.contains("-UITestInMemoryStore"),
                             resetState: arguments.contains("-UITestResetState"),
                             forceSampleData: arguments.contains("-UITestForceSampleData"),
                             forceOpaqueSurfaces: arguments.contains("-UITestReduceTransparency"),
                             skipOnboarding: arguments.contains("-UITestSkipOnboarding"),
                             simulateNewTicket: arguments.contains("-UITestSimulateNewTicket"),
                             initialRoute: value(after: "-UITestRoute"),
                             initialTab: value(after: "-UITestTab"))
    }
}
