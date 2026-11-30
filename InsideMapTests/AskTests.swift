import XCTest
@testable import InsideMap

/// "AI에게 묻기"의 질문 이해(낱말 대조)와 사실 문장 생성 검증.
final class AskTests: XCTestCase {
    func testKeywordTopics() {
        XCTAssertEqual(KeywordInterpreter.topics(for: "수유실 있어요?"), [.nursingRoom])
        XCTAssertEqual(KeywordInterpreter.topics(for: "엘리베이터는 어디에 있나요?"), [.elevator])
        XCTAssertEqual(KeywordInterpreter.topics(for: "유모차 맡길 데 있나"), [.strollerStorage])
        XCTAssertEqual(KeywordInterpreter.topics(for: "휠체어 빌릴 수 있나요"), [.wheelchairRental])
        XCTAssertEqual(KeywordInterpreter.topics(for: "휠체어로 자리까지 계단 없이 갈 수 있어?"), [.route])
        XCTAssertEqual(KeywordInterpreter.topics(for: "불나면 어디로 나가요"), [.evacuation])
        XCTAssertEqual(KeywordInterpreter.topics(for: "Is there an accessible toilet?"), [.restroom])
        XCTAssertTrue(KeywordInterpreter.topics(for: "앞사람이 일어서면 무대가 보이나요?").contains(.sightline))
        XCTAssertEqual(Set(KeywordInterpreter.topics(for: "주차는 어디에 하고 몇 시까지 가야 해요?")), [.parking, .arrivalTime])
    }

    func testKeywordInterpreterDoesNotGuess() {
        // 뜻이 분명한 낱말이 없으면 낱말 대조는 아무 주제도 고르지 않는다(기기 내 모델에 넘기거나 "정보 없음"으로 답한다).
        XCTAssertEqual(KeywordInterpreter.topics(for: "티켓 환불은 어떻게 해요"), [])
        XCTAssertEqual(KeywordInterpreter.topics(for: "차 가지고 가도 될까요?"), [])
        XCTAssertEqual(KeywordInterpreter.topics(for: "우산을 대여해 주나요"), [], "휠체어가 없는 대여 질문은 휠체어 대여로 보지 않는다")
    }

    @MainActor
    private func kspoFacts(mobility: MobilityType = .manualWheelchair) throws -> [VenueFact] {
        let repository = BundleVenueRepository(bundle: .main)
        let venue = try XCTUnwrap(repository.venues.first { $0.id == "kspo_dome" })
        return VenueFactBuilder.facts(.init(venue: venue, scene: repository.scene(for: venue.id), park: repository.park,
                                            mobility: mobility, congestion: []))
    }

    @MainActor
    func testEveryTopicHasAtLeastOneFact() throws {
        let facts = try kspoFacts()
        for topic in AskTopic.allCases {
            XCTAssertFalse(facts.filter { $0.topic == topic }.isEmpty, "\(topic) 주제의 답이 있어야 한다(정보가 없다는 문장 포함)")
        }
        XCTAssertEqual(Set(facts.map(\.id)).count, facts.count, "사실 id 중복")
    }

    @MainActor
    func testMissingFacilitiesAreNotDeniedOrInvented() throws {
        // KSPO DOME 평면도에는 수유실 표시가 없다. "없다"고 단정하지 않고 자료에 표시가 없다고 말해야 한다.
        let nursing = try kspoFacts().filter { $0.topic == .nursingRoom }
        XCTAssertEqual(nursing.count, 1)
        XCTAssertTrue(nursing[0].needsCheck)
        XCTAssertTrue(nursing[0].text.contains("없다는 뜻이 아니라"))
    }

    @MainActor
    func testUnverifiedElevatorIsFlagged() throws {
        // KSPO DOME의 엘리베이터는 도면 기호로 추정한 위치여서 현장 확인 표시가 붙어야 한다.
        let elevator = try XCTUnwrap(try kspoFacts().first { $0.topic == .elevator })
        XCTAssertTrue(elevator.needsCheck)
    }

    @MainActor
    func testSightlineFactMatchesCalculator() throws {
        let fact = try XCTUnwrap(try kspoFacts().first { $0.id == "sightline.ratio" })
        XCTAssertTrue(fact.text.contains("100%"), fact.text)
        XCTAssertTrue(fact.text.contains("약 0%"), fact.text)
        XCTAssertTrue(fact.needsCheck, "휠체어석 좌표는 추정값이므로 현장 확인 표시가 붙어야 한다")
    }

    @MainActor
    func testRouteFactNeverClaimsVerifiedStepFreeForKspo() throws {
        let facts = try kspoFacts().filter { $0.topic == .route }
        XCTAssertFalse(facts.contains { $0.id == "route.stepfree" })
        XCTAssertTrue(facts.contains { $0.id == "route.unverified" })
    }

    @MainActor
    func testEvacuationAlwaysDefersToStaff() throws {
        let facts = try kspoFacts().filter { $0.topic == .evacuation }
        XCTAssertTrue(facts.contains { $0.id == "evacuation.staff" })
        XCTAssertFalse(facts.contains { $0.id == "evacuation.routes" && !$0.needsCheck })
    }
}
