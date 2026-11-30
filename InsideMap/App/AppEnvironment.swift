import Foundation
import SwiftData
import SwiftUI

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
        performances = DefaultPerformanceRepository(config: effectiveConfig, cache: cache, venues: venueRepository.venues)
        parking = DefaultParkingRepository(config: effectiveConfig, cache: cache)
        reports = ReportStoreFactory.make(config: effectiveConfig, container: container)
        notifications = NotificationScheduler()
        shared = SharedStore(appGroupID: config.appGroupID)
        mobility = UserDefaults.standard.string(forKey: Self.mobilityKey).flatMap(MobilityType.init(rawValue:)) ?? .manualWheelchair
        hasChosenMobility = UserDefaults.standard.bool(forKey: Self.chosenKey)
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

    static var current: LaunchOptions {
        let arguments = ProcessInfo.processInfo.arguments
        return LaunchOptions(inMemoryStore: arguments.contains("-UITestInMemoryStore"),
                             resetState: arguments.contains("-UITestResetState"),
                             forceSampleData: arguments.contains("-UITestForceSampleData"),
                             forceOpaqueSurfaces: arguments.contains("-UITestReduceTransparency"))
    }
}
