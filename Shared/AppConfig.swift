import Foundation

/// 빌드 설정(Config/Secrets.xcconfig → Info.plist)에서 읽어 온 실행 환경 값.
/// 값이 비어 있으면 해당 데이터는 번들 샘플로 대체된다.
struct AppConfig: Sendable {
    let parkingAPIKey: String?
    let kcisaServiceKey: String?
    let dataGoKrServiceKey: String?
    let cloudKitContainerID: String?
    let appGroupID: String?

    static let current = AppConfig(bundle: .main)

    init(bundle: Bundle) {
        func value(_ key: String) -> String? {
            guard let raw = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // 치환되지 않은 빌드 변수("$(NAME)")는 값이 없는 것으로 취급한다.
            if trimmed.isEmpty || trimmed.hasPrefix("$(") { return nil }
            return trimmed
        }
        parkingAPIKey = value("KSPOParkingAPIKey")
        kcisaServiceKey = value("KCISAServiceKey")
        dataGoKrServiceKey = value("DataGoKrServiceKey")
        cloudKitContainerID = value("CloudKitContainerID")
        appGroupID = value("AppGroupID")
    }

    init(parkingAPIKey: String? = nil, kcisaServiceKey: String? = nil, dataGoKrServiceKey: String? = nil,
         cloudKitContainerID: String? = nil, appGroupID: String? = nil) {
        self.parkingAPIKey = parkingAPIKey
        self.kcisaServiceKey = kcisaServiceKey
        self.dataGoKrServiceKey = dataGoKrServiceKey
        self.cloudKitContainerID = cloudKitContainerID
        self.appGroupID = appGroupID
    }
}

/// 공공데이터 식별 정보. 화면의 출처 표기와 기획서의 활용 데이터 표에 같은 값을 쓴다.
struct DatasetInfo: Hashable, Sendable {
    let identifier: String
    let nameKo: String
    let nameEn: String

    static let parkingRealtime = DatasetInfo(identifier: "15168686", nameKo: "실시간 주차현황", nameEn: "Real-time Parking Status")
    static let parkingCongestion = DatasetInfo(identifier: "15164156", nameKo: "주차장 혼잡도 정보", nameEn: "Parking Congestion Records")
    static let performancePoster = DatasetInfo(identifier: "15099006", nameKo: "공연 포스터 정보", nameEn: "Performance Poster Info")
    static let performanceEnglish = DatasetInfo(identifier: "15149169", nameKo: "영문 공연정보", nameEn: "English Performance Info")
    static let performanceAPI = DatasetInfo(identifier: "3037877", nameKo: "올림픽공원 공연정보", nameEn: "Olympic Park Performance Info")
    static let rentalAPI = DatasetInfo(identifier: "15015212", nameKo: "올림픽공원 대관정보", nameEn: "Olympic Park Venue Rental Info")
    static let immersiveContent = DatasetInfo(identifier: "15127487", nameKo: "올림픽공원 공연장 실감형 콘텐츠", nameEn: "Olympic Park Venue 3D Content")
}
