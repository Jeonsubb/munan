import UIKit
import XCTest

/// 시연 영상용 시나리오. `tools/demo/record_demo.sh`가 이 시험을 실행하면서 시뮬레이터 화면을 녹화한다.
/// 장면 전환 시각과 시뮬레이터 설정 변경 요청은 NSLog로 남기고, 녹화 스크립트가 로그를 읽어 자막 시각과 설정을 맞춘다.
final class DemoScenarioTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func scene(_ number: Int, _ caption: String) {
        NSLog("DEMOSCENE|%d|%@", number, caption)
    }

    /// 녹화 스크립트에 시뮬레이터 설정 변경을 요청한다(큰 글씨, 대비 증가는 XCUITest에서 직접 바꿀 수 없다).
    /// 시뮬레이터 클립보드에 요청을 적어 두면 녹화 스크립트가 `simctl pbpaste`로 읽어 실행한다(로그보다 지연이 짧다).
    private var commandCounter = 0
    private func host(_ command: String) {
        commandCounter += 1
        UIPasteboard.general.string = "DEMOCMD|\(commandCounter)|\(command)"
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// 장면 사이에 화면을 읽을 시간을 둔다. 영상 길이를 3분 안에 맞추기 위해 한꺼번에 조절할 수 있게 배율을 둔다.
    private func pause(_ seconds: Double) {
        Thread.sleep(forTimeInterval: seconds * 0.28)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tap(_ identifier: String, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        XCTAssertTrue(target.waitForExistence(timeout: timeout), "\(identifier) 요소가 없습니다", file: file, line: line)
        var swipes = 0
        while !target.isHittable && swipes < 14 {
            app.swipeUp(velocity: 900)
            swipes += 1
        }
        // 스크롤이 멈추기 전에 누르면 누름이 스크롤 정지로 처리되어 버튼이 눌리지 않는다.
        if swipes > 0 { Thread.sleep(forTimeInterval: 0.5) }
        // 기능 타일이 하단 고정 버튼이나 탭 막대에 가려져 있으면, 가려지지 않는 높이까지 조금씩 올린다.
        if identifier.hasPrefix("feature.") {
            var moves = 0
            while target.frame.maxY > app.frame.height - 270 && moves < 5 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)))
                moves += 1
            }
            while target.frame.minY < 120 && moves < 8 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
                moves += 1
            }
            if moves > 0 { Thread.sleep(forTimeInterval: 0.5) }
        }
        target.tap()
    }

    private func scrollDown(_ times: Int = 1, velocity: XCUIGestureVelocity = 700) {
        for _ in 0..<times {
            app.swipeUp(velocity: velocity)
            pause(0.5)
        }
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(0.7)
    }

    private func allowNotificationsIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["허용", "Allow"] {
            let button = springboard.buttons[title]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                return
            }
        }
    }

    func testDemoScenario() throws {
        app = XCUIApplication.insideMap()
        app.launch()

        // 0. 앱 소개 가이드와 이동 유형 선택
        XCTAssertTrue(element("guide.next").waitForExistence(timeout: 30))
        // 앱 화면이 처음 나타난 시각. 녹화 영상의 시간축을 맞추는 첫 번째 기준점으로 쓴다.
        NSLog("DEMOSYNC|appear")
        scene(0, "앱 소개: 문 안쪽 지도는 출입문에서 좌석까지의 길과 그 자리의 시야를 예매 전에 보여 줍니다")
        pause(6.0)
        for _ in 0..<3 {
            tap("guide.next")
            pause(5.0)
        }
        tap("guide.next")
        scene(3, "개인 설정: 이동 유형에 따라 경로와 안내가 달라집니다")
        pause(2.0)
        tap("mobility.powerWheelchair")
        pause(2.5)
        tap("guide.start")

        // 1. 홈: 공연 목록과 공연장별 필터
        scene(1, "홈: 주간 공연 목록과 공연장별 필터 · 영문 공연정보(15149169), 공연 포스터 정보(15099006)")
        XCTAssertTrue(element("home.mobilityCard").waitForExistence(timeout: 30))
        pause(2.0)
        tap("home.filter.kspo_dome")
        pause(1.2)
        tap("home.week.jump")
        pause(2.0)
        tap("home.performance.en-B046-8006")

        // 2. 공연 상세와 예매 표시
        scene(2, "공연 상세와 예매 표시: 추천 도착 시각과 당일 알림 · 주차장 혼잡도 정보(15164156)")
        pause(2.0)
        tap("detail.bookButton")
        allowNotificationsIfAsked()
        XCTAssertTrue(element("detail.bookingMessage").waitForExistence(timeout: 10))
        pause(5.0)

        // 4. 주차
        tap("feature.parking")
        scene(4, "주차: 실시간 주차 대수와 요일·시간대별 혼잡 경향 · 실시간 주차현황(15168686), 주차장 혼잡도 정보(15164156)")
        XCTAssertTrue(element("parking.count").waitForExistence(timeout: 20))
        pause(4.0)
        scrollDown(1, velocity: 900)
        pause(3.0)
        tap("parking.chart")
        pause(4.0)
        back()

        // 5. 문 안쪽 동선
        tap("feature.route")
        scene(5, "문 안쪽 동선: 출입문에서 휠체어석까지 단계별 안내 · 공식 평면도와 좌석 배치도")
        XCTAssertTrue(element("route.summary").waitForExistence(timeout: 15))
        pause(4.0)
        scrollDown(2, velocity: 900)
        pause(3.0)
        scrollDown(1, velocity: 900)
        pause(3.0)

        // 6. 3D 좌석 시야
        tap("route.toSeatView")
        scene(6, "3D 좌석 시야: 휠체어석 눈높이 1.2m와 앞줄 기립 시 가시 비율 · 공연장 실감형 콘텐츠(15127487)")
        XCTAssertTrue(element("seatView.summary").waitForExistence(timeout: 30))
        pause(3.5)
        let toggle = app.switches["seatView.standingToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if toggle.switches.firstMatch.exists { toggle.switches.firstMatch.tap() } else { toggle.tap() }
        pause(5.0)
        back()
        back()

        // AI에게 묻기
        tap("feature.ask")
        scene(61, "AI에게 묻기: 기기 안의 AI가 질문을 이해하고, 답은 확인된 데이터에서 그대로 · Apple Foundation Models(기기 내 실행, 서버 없음)")
        XCTAssertTrue(element("ask.intro").waitForExistence(timeout: 20))
        pause(4.0)
        app.buttons["차 가지고 가도 될까요?"].tap()
        XCTAssertTrue(element("ask.understanding").waitForExistence(timeout: 20))
        pause(9.0)
        back()

        // 7. 편의시설
        tap("feature.facilities")
        scene(7, "편의시설: 장애인 화장실 등 층별 위치와 검색 · 공식 평면도")
        pause(2.5)
        tap("facilities.kind.restroomAccessible")
        pause(1.5)
        tap("facilities.row.wc_acc_2f_nw")
        pause(4.0)
        back()

        // 8. 비상 대피
        tap("feature.evacuation")
        scene(8, "비상 대피: 좌석 구역별 대피 경로, 오프라인에서도 열람 · 공식 평면도")
        XCTAssertTrue(element("evacuation.caution").waitForExistence(timeout: 10))
        pause(4.0)
        scrollDown(1)
        pause(4.0)
        back()

        // 9. 기획사 모드
        tap("feature.planner")
        scene(9, "기획사 모드: 무대와 스크린 배치에 따른 휠체어석 시야 점수, PDF 내보내기 · 공연장 실감형 콘텐츠(15127487)")
        XCTAssertTrue(element("planner.summary").waitForExistence(timeout: 30))
        pause(2.5)
        // 추가 버튼이 하단 고정 영역에 가려지지 않도록 먼저 조금 올린다.
        app.swipeUp(velocity: 500)
        Thread.sleep(forTimeInterval: 0.6)
        tap("planner.addScreen")
        XCTAssertTrue(element("planner.remove").waitForExistence(timeout: 5), "스크린이 추가되어 선택되어야 한다")
        app.swipeDown(velocity: 2000)
        pause(1.5)
        let map = element("planner.map")
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        // 스크린을 무대 옆(X -17m, Z 14m)에서 휠체어석 중앙 앞(X 0m, Z -26m)으로 끌어 옮긴다.
        // 끌기 동작은 요청한 거리보다 짧게 움직이므로, 배치도의 접근성 값에서 현재 위치를 읽어 가며 최대 세 번 보정한다.
        dragScreen(on: map, to: (x: 0, z: -26))
        XCTAssertTrue(element("planner.summary").label.contains("못 미칩니다"), "스크린이 시야를 가려 경고가 나와야 한다: \(element("planner.summary").label)")
        pause(3.0)
        scrollDown(1, velocity: 900)
        pause(4.0)
        tap("planner.export")
        XCTAssertTrue(app.buttons["pdf.close"].waitForExistence(timeout: 15))
        pause(3.5)
        app.buttons["pdf.close"].tap()
        pause(1.0)
        back()

        // 10. 사용자 제보
        app.tabBars.buttons.element(boundBy: 3).tap()
        scene(10, "사용자 제보: 동선 장애물을 사진과 함께 신고하고 다른 사용자가 확인 · 기기 내 저장(CloudKit 설정 시 공개 DB)")
        pause(1.0)
        tap("reports.compose")
        let field = element("composer.text")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("통로에 장비 상자가 있습니다.")
        pause(1.0)
        app.swipeUp(velocity: 800)
        attachPhotoIfPossible()
        pause(1.0)
        tap("composer.submit")
        XCTAssertTrue(element("reports.confirm").waitForExistence(timeout: 15))
        pause(2.0)
        tap("reports.confirm")
        pause(3.0)

        // 11. 접근성 설정 전환
        app.tabBars.buttons.element(boundBy: 1).tap()
        tap("venues.row.kspo_dome")
        scene(11, "접근성: 큰 글씨, 대비 증가, 다크 모드에서도 같은 화면 구성")
        pause(1.5)
        host("content_size accessibility-extra-large")
        pause(4.0)
        host("increase_contrast enabled")
        pause(3.5)
        NSLog("DEMOSYNC|dark")
        XCUIDevice.shared.appearance = .dark
        pause(5.0)
        host("content_size large")
        host("increase_contrast disabled")
        pause(2.0)
        XCUIDevice.shared.appearance = .light
        pause(1.0)

        // 12. 영어 전환
        app.terminate()
        app = XCUIApplication.insideMap(language: "en", extra: ["-UITestSkipOnboarding"])
        app.launch()
        scene(12, "다국어: 영어 화면에서는 영문 공연정보(15149169)를 사용합니다")
        XCTAssertTrue(element("home.mobilityCard").waitForExistence(timeout: 30))
        pause(4.0)
        app.tabBars.buttons.element(boundBy: 1).tap()
        tap("venues.row.kspo_dome")
        pause(2.0)
        tap("feature.seat")
        XCTAssertTrue(element("seatView.summary").waitForExistence(timeout: 30))
        pause(5.0)
        scene(13, "")
    }

    private func screenPosition(on map: XCUIElement) -> (x: Double, z: Double)? {
        let value = map.value as? String ?? ""
        guard let regex = try? NSRegularExpression(pattern: "스크린 1 위치 X (-?[0-9]+)미터, Z (-?[0-9]+)미터"),
              let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let rx = Range(match.range(at: 1), in: value), let rz = Range(match.range(at: 2), in: value),
              let x = Double(value[rx]), let z = Double(value[rz]) else { return nil }
        return (x, z)
    }

    private func dragScreen(on map: XCUIElement, to target: (x: Double, z: Double)) {
        // KSPO DOME 배치도 이미지는 1646×1647px, 미터당 12px이고 이미지 중심이 모델 원점이다.
        func point(_ x: Double, _ z: Double) -> CGVector {
            CGVector(dx: min(max(0.5 + x * 12 / 1646, 0.03), 0.97), dy: min(max(0.5 + z * 12 / 1647, 0.03), 0.97))
        }
        var gain = 2.0
        for _ in 1...3 {
            guard let now = screenPosition(on: map) else { return }
            let dx = target.x - now.x, dz = target.z - now.z
            // 휠체어석 중앙 바로 앞이면 경고가 나오므로, 이 범위에 들어오면 더 옮기지 않는다.
            if abs(dx) <= 3 && abs(dz) <= 5 { return }
            if element("planner.summary").label.contains("못 미칩니다") { return }
            map.coordinate(withNormalizedOffset: point(now.x, now.z))
                .press(forDuration: 0.3, thenDragTo: map.coordinate(withNormalizedOffset: point(now.x + dx * gain, now.z + dz * gain)),
                       withVelocity: 150, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 0.5)
            if let after = screenPosition(on: map) {
                let moved = ((after.x - now.x) * (after.x - now.x) + (after.z - now.z) * (after.z - now.z)).squareRoot()
                let asked = (dx * dx + dz * dz).squareRoot() * gain
                if moved > 1 { gain = min(max(asked / moved, 1.0), 2.5) }
            }
        }
    }

    /// 사진 선택기에서 첫 사진을 고른다. 선택기를 조작할 수 없으면 사진 없이 진행한다.
    private func attachPhotoIfPossible() {
        let picker = element("composer.photoPicker")
        guard picker.waitForExistence(timeout: 5) else { return }
        if !picker.isHittable { app.swipeUp(velocity: 600) }
        picker.tap()
        // 사진 선택기의 사진 칸(식별자 PXGGridLayout-Info) 가운데 첫 번째를 고른다.
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        if photo.waitForExistence(timeout: 8) {
            // 사진 칸은 hittable로 보고되지 않으므로 좌표로 누른다.
            photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.5)
        } else if app.buttons["취소"].exists {
            app.buttons["취소"].tap()
        } else if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        }
    }
}
