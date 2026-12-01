import XCTest
@testable import InsideMap

/// 응답 해석과 번들 데이터 검증.
final class DataTests: XCTestCase {
    func testParkingResponseObservedFromLiveAPI() {
        // 2026-11-30에 실제 API에서 받은 응답 본문
        XCTAssertEqual(ParkingAPIClient.parseParkedCount(Data(#"[{"parking_sum":1054}]"#.utf8)), 1054)
    }

    func testParkingResponseAlternativeShapes() {
        XCTAssertEqual(ParkingAPIClient.parseParkedCount(Data(#"{"parking_sum":"2600"}"#.utf8)), 2600)
        XCTAssertEqual(ParkingAPIClient.parseParkedCount(Data("<response><parking_sum>731</parking_sum></response>".utf8)), 731)
        XCTAssertNil(ParkingAPIClient.parseParkedCount(Data("서비스 점검중".utf8)))
        XCTAssertNil(ParkingAPIClient.parseParkedCount(Data(#"[{"parking_sum":-1}]"#.utf8)))
    }

    func testPerformanceDateParsingHandlesFreeFormText() throws {
        let calendar = Calendar.seoul
        let a = try XCTUnwrap(PerformanceDateParser.range(in: "2008-12-13(토) 7:00 / 2008-12-14(일) 6:00"))
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: a.start), DateComponents(year: 2008, month: 12, day: 13))
        XCTAssertEqual(calendar.component(.day, from: a.end), 14)
        let b = try XCTUnwrap(PerformanceDateParser.range(in: "2009- 11- 14(토) 7:30, 2009-11-15(일) 2:00"))
        XCTAssertEqual(calendar.component(.day, from: b.start), 14)
        let c = try XCTUnwrap(PerformanceDateParser.range(in: "2026-10-17"))
        XCTAssertEqual(c.start, c.end)
        XCTAssertNil(PerformanceDateParser.range(in: "일정 미정"))
    }

    func testKcisaEntityDecoding() {
        // 문화공공데이터광장 공식 미리보기에서 확인한 이중 인코딩
        XCTAssertEqual(OpenDataClient.decodeEntities("20251231 입출차정보&&#35;40;추가정보&&#35;41;"), "20251231 입출차정보(추가정보)")
        XCTAssertEqual(OpenDataClient.decodeEntities("https:&#x2F;&#x2F;www.ksponco.or.kr"), "https://www.ksponco.or.kr")
        XCTAssertEqual(OpenDataClient.decodeEntities("입구:남2문입구&#35;2"), "입구:남2문입구#2")
    }

    func testKcisaItemsParseJSONAndXML() {
        let json = #"{"response":{"header":{"resultCode":"0000"},"body":{"items":{"item":[{"title":"공연 A","spatial":"KSPO DOME","temporalCoverage":"2026-12-05"}]}}}}"#
        let fromJSON = OpenDataClient.parseKcisaItems(Data(json.utf8))
        XCTAssertEqual(fromJSON.first?["spatial"], "KSPO DOME")
        let xml = "<response><body><items><item><title>공연 B</title><spatial>올림픽홀</spatial></item></items></body></response>"
        let fromXML = OpenDataClient.parseKcisaItems(Data(xml.utf8))
        XCTAssertEqual(fromXML.first?["title"], "공연 B")
    }

    func testServiceKeyEncoding() {
        XCTAssertEqual(OpenDataClient.encodeKey("ab+c/d=="), "ab%2Bc%2Fd%3D%3D")
        XCTAssertEqual(OpenDataClient.encodeKey("ab%2Bc"), "ab%2Bc", "이미 인코딩된 키는 다시 인코딩하지 않는다")
    }

    func testCongestionAnalysisRecommendsHourBeforeCrowding() {
        // 토요일(weekday 7): 10시는 원활, 12시부터 혼잡 이상이 절반을 넘는다.
        func record(_ hour: Int, _ level: CongestionLevel, _ seq: Int) -> CongestionRecord {
            CongestionRecord(seq: seq, lotId: 1, lot: "P5", level: level, date: "2026-06-06", hour: hour)
        }
        let records = [record(10, .smooth, 1), record(10, .smooth, 2), record(10, .smooth, 3),
                       record(12, .busy, 4), record(12, .full, 5), record(12, .smooth, 6),
                       record(14, .full, 7), record(14, .full, 8), record(14, .full, 9)]
        XCTAssertEqual(records[0].weekday(), 7)
        XCTAssertEqual(CongestionAnalysis.recommendedArrivalHour(records, weekday: 7), 11)
        XCTAssertNil(CongestionAnalysis.recommendedArrivalHour(records, weekday: 2), "기록이 없는 요일은 추천하지 않는다")
        // 0시로 찍힌 기록(시각 누락으로 보이는 일괄 등록)은 추천 계산에서 뺀다. 그대로 쓰면 "0시 이전 도착"이 나온다.
        let midnight = [record(0, .full, 10), record(0, .full, 11), record(0, .full, 12)]
        XCTAssertEqual(CongestionAnalysis.recommendedArrivalHour(records + midnight, weekday: 7), 11)
        let buckets = CongestionAnalysis.buckets(records)
        XCTAssertEqual(buckets.first { $0.hour == 14 }?.dominant, .full)
    }

    @MainActor
    func testTicketWatcherDetectsOnlyNewUpcomingPerformancesAtFollowedVenues() {
        let calendar = Calendar.seoul
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        func make(_ id: String, venue: String?, day: Int) -> Performance {
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day))
            return Performance(id: id, title: id, dateText: "", startDate: date, endDate: date, venueText: nil, venueID: venue,
                               artist: nil, imageURL: nil, detailURL: nil, datasetID: "x")
        }
        let current = [make("old", venue: "kspo_dome", day: 20), make("new", venue: "kspo_dome", day: 20),
                       make("other", venue: "sk_handball", day: 20), make("ended", venue: "kspo_dome", day: -5), make("novenue", venue: nil, day: 20)]
        let found = TicketWatcher.detect(current: current, seen: ["old"], followed: ["kspo_dome"], now: now, includePast: false)
        XCTAssertEqual(found.map(\.id), ["new"])
        XCTAssertEqual(TicketWatcher.detect(current: current, seen: ["old"], followed: [], now: now, includePast: false).count, 0)
    }

    func testVenueAliasMatching() {
        let venue = Venue(id: "kspo_dome", name: LocalizedText(ko: "KSPO DOME", en: "KSPO DOME"), aliases: ["체조경기장"], summary: nil,
                          sources: [], floors: [], places: [], links: [], seatZones: [], evacuation: [])
        XCTAssertTrue(venue.matches(venueText: "kspo dome"))
        XCTAssertTrue(venue.matches(venueText: "2026 CONCERT TOUR ENCORE in KSPO DOME"))
        XCTAssertTrue(venue.matches(venueText: "올림픽 체조경기장"))
        XCTAssertFalse(venue.matches(venueText: "올림픽홀"))
        XCTAssertFalse(venue.matches(venueText: ""))
    }

    @MainActor
    func testBundledVenueDataIsConsistent() throws {
        // 번들의 공연장 JSON이 모두 해석되고, 링크·좌석 구역·대피 경로가 존재하는 장소만 가리키는지 확인한다.
        let repository = BundleVenueRepository(bundle: Bundle(for: DataTestsBundleMarker.self).testHostBundle)
        XCTAssertEqual(Set(repository.venues.map(\.id)), ["kspo_dome", "sk_handball", "woori_art_hall", "lakeside_stage", "lawn_88"])
        for venue in repository.venues {
            let ids = Set(venue.places.map(\.id))
            XCTAssertEqual(ids.count, venue.places.count, "\(venue.id): 장소 id 중복")
            for link in venue.links {
                XCTAssertTrue(ids.contains(link.from) && ids.contains(link.to), "\(venue.id): 링크 \(link.id)")
            }
            for zone in venue.seatZones { XCTAssertTrue(ids.contains(zone.placeId), "\(venue.id): 좌석 구역 \(zone.id)") }
            for route in venue.evacuation {
                XCTAssertTrue(ids.contains(route.exitPlaceId), "\(venue.id): 대피 출구")
                XCTAssertTrue(route.via.allSatisfy(ids.contains), "\(venue.id): 대피 경유지")
                // 근거 없이 무계단이라고 적힌 대피 경로가 있어서는 안 된다.
                if route.stepFree == true { XCTAssertTrue(route.verified, "\(venue.id): 무계단 대피 경로는 확인된 것이어야 한다") }
            }
            for place in venue.places where place.plan != nil {
                XCTAssertTrue((0...1).contains(place.plan!.x) && (0...1).contains(place.plan!.y), "\(venue.id): \(place.id) 좌표 범위")
            }
            XCTAssertNotNil(repository.scene(for: venue.id), "\(venue.id): 장면 설정")
        }
        XCTAssertEqual(repository.park.parkingLots.count, 11)
    }

    @MainActor
    func testKspoDomeWheelchairRouteExistsWithoutStairs() throws {
        let repository = BundleVenueRepository(bundle: Bundle(for: DataTestsBundleMarker.self).testHostBundle)
        let venue = try XCTUnwrap(repository.venues.first { $0.id == "kspo_dome" })
        let zone = try XCTUnwrap(venue.seatZones.first)
        let gates = venue.places.filter { $0.kind == .gate }.map(\.id)
        let plan = try XCTUnwrap(RoutePlanner.best(venue: venue, fromAnyOf: gates, to: zone.placeId, mobility: .manualWheelchair,
                                                   options: RoutePlanner.options(for: venue, scene: repository.scene(for: venue.id))))
        XCTAssertFalse(plan.containsStairs)
        XCTAssertFalse(plan.isFullyVerifiedStepFree, "평면도만으로는 무계단을 확인할 수 없으므로 확인됨으로 표시되면 안 된다")
    }

    @MainActor
    func testSampleRepositoriesLoadBundledData() async {
        let bundle = Bundle(for: DataTestsBundleMarker.self).testHostBundle
        let venues = BundleVenueRepository(bundle: bundle)
        let performances = DefaultPerformanceRepository(config: AppConfig(), cache: nil, venues: venues.venues, bundle: bundle)
        let ko = await performances.performances(language: .ko, forceRefresh: true)
        XCTAssertEqual(ko.origin, .sample)
        XCTAssertGreaterThan(ko.value.count, 400)
        XCTAssertTrue(ko.value.contains { $0.venueID == "kspo_dome" })
        let en = await performances.performances(language: .en, forceRefresh: true)
        XCTAssertEqual(en.value.count, 286)
        XCTAssertTrue(en.value.allSatisfy { $0.datasetID == DatasetInfo.performanceEnglish.identifier })

        let parking = DefaultParkingRepository(config: AppConfig(), cache: nil, bundle: bundle)
        let realtime = await parking.realtime(forceRefresh: true)
        XCTAssertEqual(realtime.origin, .sample)
        XCTAssertEqual(realtime.value.parkedCount, 1054)
        let congestion = await parking.congestion()
        XCTAssertEqual(congestion.value.count, 699)
        XCTAssertEqual(Set(congestion.value.map(\.level)), Set(CongestionLevel.allCases))
    }
}

final class DataTestsBundleMarker {}

extension Bundle {
    /// 단위 테스트는 앱 안에서 실행되므로 리소스는 앱 번들에 있다.
    var testHostBundle: Bundle { .main }
}
