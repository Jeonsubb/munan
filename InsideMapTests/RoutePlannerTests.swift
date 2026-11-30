import XCTest
@testable import InsideMap

/// 이동 유형에 따른 경로 선택 검증.
final class RoutePlannerTests: XCTestCase {
    private func place(_ id: String, _ kind: PlaceKind, floor: String = "1F", x: Double = 0, y: Double = 0) -> VenuePlace {
        VenuePlace(id: id, kind: kind, floor: floor, name: LocalizedText(ko: id, en: id), plan: PlanPoint(x: x, y: y),
                   verified: true, sourceId: nil, note: nil)
    }

    private func link(_ id: String, _ from: String, _ to: String, _ kind: LinkKind = .walk, distance: Double? = 10,
                      stepFree: Bool? = true, verified: Bool = true) -> VenueLink {
        VenueLink(id: id, from: from, to: to, kind: kind, distanceM: distance, slopePercent: nil, doorWidthCm: nil,
                  stepFree: stepFree, verified: verified, sourceId: nil, note: nil)
    }

    /// 문 A에서는 짧은 계단 경로, 문 B에서는 긴 무계단 경로로 좌석에 닿는 공연장.
    private func venue(extraLinks: [VenueLink] = []) -> Venue {
        Venue(id: "test", name: LocalizedText(ko: "시험", en: "Test"), aliases: [], summary: nil, sources: [],
              floors: [VenueFloor(id: "1F", name: LocalizedText(ko: "1층", en: "1F"), planImage: nil, planAspect: 1, sourceId: nil, note: nil)],
              places: [place("gateA", .gate), place("gateB", .gate, x: 1), place("hall", .concourse, x: 0.5, y: 0.5),
                       place("lift", .elevator, x: 0.6, y: 0.6), place("seat", .seatZone, x: 0.5, y: 1)],
              links: [link("stairs", "gateA", "seat", .stairs, distance: 8, stepFree: false),
                      link("b1", "gateB", "hall", distance: 30),
                      link("b2", "hall", "seat", distance: 30)] + extraLinks,
              seatZones: [SeatZone(id: "wc", placeId: "seat", name: LocalizedText(ko: "휠체어석", en: "Wheelchair"), capacity: nil,
                                   capacityNote: nil, verified: true, sourceId: nil)],
              evacuation: [])
    }

    func testWheelchairNeverUsesStairs() throws {
        let plan = try XCTUnwrap(RoutePlanner.best(venue: venue(), fromAnyOf: ["gateA", "gateB"], to: "seat", mobility: .manualWheelchair))
        XCTAssertEqual(plan.start.id, "gateB")
        XCTAssertFalse(plan.containsStairs)
        XCTAssertEqual(plan.totalDistanceM, 60)
        XCTAssertTrue(plan.isFullyVerifiedStepFree)
    }

    func testStrollerAlsoExcludesStairs() throws {
        let plan = try XCTUnwrap(RoutePlanner.best(venue: venue(), fromAnyOf: ["gateA", "gateB"], to: "seat", mobility: .stroller))
        XCTAssertFalse(plan.containsStairs)
    }

    func testWheelchairFromStairsOnlyGateStillRoutesAround() {
        // 문 A에서 출발해도 계단을 쓰지 않는다. 문 A와 이어진 무계단 링크가 없으므로 경로가 없어야 한다.
        let result = RoutePlanner.plan(venue: venue(), from: "gateA", to: "seat", mobility: .powerWheelchair)
        XCTAssertEqual(result, .failure(.noAccessiblePath))
    }

    func testWalkingAidPrefersStepFreeButMayUseStairsAsLastResort() throws {
        // 보행 보조: 무계단 경로가 있으면 그쪽을 고른다.
        let preferred = try XCTUnwrap(RoutePlanner.best(venue: venue(), fromAnyOf: ["gateA", "gateB"], to: "seat", mobility: .walkingAid))
        XCTAssertEqual(preferred.start.id, "gateB")
        // 계단밖에 없는 출발점에서는 계단 경로를 경고와 함께 돌려준다.
        guard case .success(let fallback) = RoutePlanner.plan(venue: venue(), from: "gateA", to: "seat", mobility: .walkingAid) else {
            return XCTFail("보행 보조는 계단 경로를 마지막 대안으로 쓸 수 있어야 한다")
        }
        XCTAssertTrue(fallback.containsStairs)
        XCTAssertTrue(fallback.steps[0].warnings.contains(.stairs))
    }

    func testUnknownStepFreeLinkIsPenalisedAgainstVerifiedRoute() throws {
        // 무계단 여부를 모르는 지름길(40m)보다 확인된 무계단 경로(60m)를 고른다.
        let shortcut = link("unknown", "gateA", "seat", distance: 40, stepFree: nil, verified: false)
        let plan = try XCTUnwrap(RoutePlanner.best(venue: venue(extraLinks: [shortcut]), fromAnyOf: ["gateA", "gateB"], to: "seat",
                                                   mobility: .manualWheelchair))
        XCTAssertEqual(plan.start.id, "gateB")
    }

    func testUnknownStepFreeLinkIsUsedWhenMuchShorterAndFlagged() throws {
        let shortcut = link("unknown", "gateA", "seat", distance: 12, stepFree: nil, verified: false)
        let plan = try XCTUnwrap(RoutePlanner.best(venue: venue(extraLinks: [shortcut]), fromAnyOf: ["gateA", "gateB"], to: "seat",
                                                   mobility: .manualWheelchair))
        XCTAssertEqual(plan.start.id, "gateA")
        XCTAssertEqual(plan.unverifiedStepCount, 1)
        XCTAssertFalse(plan.isFullyVerifiedStepFree)
        XCTAssertTrue(plan.steps[0].warnings.contains(.stepFreeUnknown))
        XCTAssertTrue(plan.steps[0].warnings.contains(.unverified))
    }

    func testTimeUsesMobilitySpeedAndElevatorWait() throws {
        let lift = [link("e1", "gateA", "lift", distance: 16), link("e2", "lift", "seat", .elevator, distance: nil)]
        guard case .success(let plan) = RoutePlanner.plan(venue: venue(extraLinks: lift), from: "gateA", to: "seat", mobility: .manualWheelchair) else {
            return XCTFail("엘리베이터 경로가 있어야 한다")
        }
        XCTAssertEqual(plan.steps.map(\.link.id), ["e1", "e2"])
        XCTAssertEqual(plan.steps[0].seconds ?? 0, 16 / MobilityType.manualWheelchair.assumedSpeedMetersPerSecond, accuracy: 0.001)
        XCTAssertEqual(plan.steps[1].seconds, RoutePlanner.assumedElevatorSeconds)
        XCTAssertNil(plan.totalDistanceM, "엘리베이터 구간은 거리가 없으므로 합계를 내지 않는다")
        XCTAssertNotNil(plan.totalSeconds)
        XCTAssertTrue(plan.steps[1].warnings.contains(.doorWidthUnknown))
    }

    func testDistanceEstimatedFromPlanScaleIsFlagged() throws {
        let unknown = link("u", "gateB", "seat", distance: nil)
        var options = RoutePlanner.Options()
        options.planWidthMeters = ["1F": 20]
        options.planAspect = ["1F": 1]
        guard case .success(let plan) = RoutePlanner.plan(venue: venue(extraLinks: [unknown]), from: "gateB", to: "seat",
                                                          mobility: .powerWheelchair, options: options) else {
            return XCTFail("경로가 있어야 한다")
        }
        // gateB(1, 0)에서 seat(0.5, 1)까지: 가로 10m, 세로 20m. 거리가 적힌 우회로(60m)보다 짧으므로 이 링크를 고른다.
        XCTAssertEqual(plan.steps.count, 1)
        XCTAssertTrue(plan.steps[0].distanceIsEstimated)
        XCTAssertEqual(plan.steps[0].distanceM ?? 0, (10.0 * 10 + 20 * 20).squareRoot(), accuracy: 0.01)
    }

    func testMissingDistanceLeavesTotalsUnknown() throws {
        let venue = venue(extraLinks: [link("u", "gateB", "seat", distance: nil)])
        guard case .success(let plan) = RoutePlanner.plan(venue: venue, from: "gateB", to: "seat", mobility: .stroller) else {
            return XCTFail("경로가 있어야 한다")
        }
        if plan.steps.count == 1 {
            XCTAssertNil(plan.totalDistanceM)
            XCTAssertNil(plan.totalSeconds)
        }
    }

    func testUnknownPlaceFails() {
        XCTAssertEqual(RoutePlanner.plan(venue: venue(), from: "nowhere", to: "seat", mobility: .stroller), .failure(.unknownPlace))
    }
}
