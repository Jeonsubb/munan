import XCTest
@testable import InsideMap

/// 가시 비율 계산 검증.
final class SightlineCalculatorTests: XCTestCase {
    private let stage = StageTarget(floorCenter: Vec3(0, 0, 0), width: 20, depth: 10, platformHeight: 1.5, yaw: 0)

    func testUnobstructedViewSeesWholeStage() {
        // 무대보다 높은 곳에서 가림 물체 없이 보면 모든 표본 점이 보인다.
        let eye = Vec3(0, 6, 40)
        let result = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [])
        XCTAssertEqual(result.visibleCount, result.totalCount)
        XCTAssertEqual(result.roundedPercent, 100)
    }

    func testWallHigherThanEyeBlocksStageBelow() {
        // 눈보다 높은 벽이 바로 앞에 있으면 그보다 낮은 무대는 전혀 보이지 않는다.
        let eye = Vec3(0, 1.2, 40)
        let wall = OccluderBox(floorCenter: Vec3(0, 0, 38), width: 30, height: 3.0, depth: 0.3)
        let result = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [wall])
        XCTAssertEqual(result.visibleCount, 0)
    }

    func testLowWallDoesNotBlockStageAboveSightline() {
        // 눈보다 낮은 벽은 눈보다 높은 곳에 있는 출연자 영역을 가리지 않는다.
        let eye = Vec3(0, 1.2, 40)
        let wall = OccluderBox(floorCenter: Vec3(0, 0, 38), width: 30, height: 0.8, depth: 0.3)
        let result = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [wall])
        XCTAssertEqual(result.visibleCount, result.totalCount)
    }

    func testStandingAudienceReducesVisibilityOnFlatFloor() {
        // 평지에서는 앞줄이 일어서면 눈높이 1.2m의 시야가 줄어든다.
        let floor = Vec3(0, 0, 30)
        let eye = SightlineCalculator.eye(atFloor: floor)
        let seated = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [])
        let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: stage.floorCenter,
                                                        config: FrontRowConfig(distance: 1.0, drop: 0))
        let standing = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [wall])
        XCTAssertLessThan(standing.ratio, seated.ratio)
        XCTAssertGreaterThan(seated.ratio, 0.9)
    }

    func testSteepRakeKeepsViewOverStandingAudience() {
        // 앞줄 바닥이 충분히 낮으면(단차 1.2m) 기립한 관객 머리 위로 무대가 보인다.
        let floor = Vec3(0, 6, 40)
        let eye = SightlineCalculator.eye(atFloor: floor)
        let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: stage.floorCenter,
                                                        config: FrontRowConfig(distance: 1.0, drop: 1.2))
        let result = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [wall])
        XCTAssertEqual(result.visibleCount, result.totalCount)
    }

    func testStandingWallFacesStageFromAnyDirection() {
        // 관람 위치가 무대의 옆쪽이어도 가림 벽은 관람 위치와 무대 사이에 놓인다.
        let floor = Vec3(35, 0, 0)
        let wall = SightlineCalculator.standingAudience(viewerFloor: floor, stageCenter: stage.floorCenter,
                                                        config: FrontRowConfig(distance: 1.5, drop: 0))
        XCTAssertEqual(wall.center.x, 33.5, accuracy: 0.001)
        XCTAssertEqual(wall.center.z, 0, accuracy: 0.001)
        let eye = SightlineCalculator.eye(atFloor: floor)
        XCTAssertTrue(wall.intersects(segmentFrom: eye, to: Vec3(0, 1.0, 0)))
    }

    func testRotatedBoxIntersection() {
        // 45도 돌린 얇은 판: 판을 가로지르는 선분은 막히고 판과 나란한 선분은 막히지 않는다.
        let box = OccluderBox(floorCenter: Vec3(0, 0, 0), width: 10, height: 4, depth: 0.2, yaw: .pi / 4)
        XCTAssertTrue(box.intersects(segmentFrom: Vec3(-3, 1, -3), to: Vec3(3, 1, 3)))
        XCTAssertFalse(box.intersects(segmentFrom: Vec3(-6, 1, 8), to: Vec3(8, 1, -6).self + Vec3(2, 0, 2)), "판과 나란히 2m 넘게 떨어진 선분은 막히지 않는다")
        XCTAssertFalse(box.intersects(segmentFrom: Vec3(-3, 6, -3), to: Vec3(3, 6, 3)), "판보다 높은 선분은 막히지 않는다")
    }

    func testConsoleBoothBetweenViewerAndStageLowersScore() {
        // 기획사 모드: 휠체어석과 무대 사이에 콘솔 부스를 두면 점수가 내려간다.
        let floor = Vec3(0, 0.5, 30)
        let eye = SightlineCalculator.eye(atFloor: floor)
        let before = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [])
        // 관람 위치에서 18m 앞(무대 가까이)에 폭 6m 부스: 무대 가운데만 가리고 양옆은 보인다.
        let console = OccluderBox(floorCenter: Vec3(0, 0, 12), width: 6, height: 2.5, depth: 4)
        let after = SightlineCalculator.visibility(eye: eye, target: stage, occluders: [console])
        XCTAssertLessThan(after.ratio, before.ratio)
        XCTAssertGreaterThan(after.ratio, 0, "부스 폭이 무대보다 좁으므로 양옆은 보인다")
    }

    func testPlatformHidesRearOfStageFromLowViewer() {
        // 무대 단보다 낮은 눈높이에서는 무대 단이 뒤쪽 낮은 점을 가린다.
        let highStage = StageTarget(floorCenter: Vec3(0, 0, 0), width: 20, depth: 10, platformHeight: 2.0, yaw: 0)
        let low = SightlineCalculator.visibility(eye: Vec3(0, 1.2, 8), target: highStage, occluders: [])
        let high = SightlineCalculator.visibility(eye: Vec3(0, 6, 30), target: highStage, occluders: [])
        XCTAssertLessThan(low.ratio, high.ratio)
    }

    func testRoundedPercentUsesFivePercentSteps() {
        XCTAssertEqual(SightlineResult(visibleCount: 126, totalCount: 180).roundedPercent, 70)
        XCTAssertEqual(SightlineResult(visibleCount: 55, totalCount: 180).roundedPercent, 30)
        XCTAssertEqual(SightlineResult(visibleCount: 0, totalCount: 0).roundedPercent, 0)
    }

    func testMeshCallbackIsHonoured() {
        let result = SightlineCalculator.visibility(eye: Vec3(0, 6, 40), target: stage, occluders: []) { _, point in point.x < 0 }
        XCTAssertGreaterThan(result.visibleCount, 0)
        XCTAssertLessThan(result.visibleCount, result.totalCount)
    }
}
