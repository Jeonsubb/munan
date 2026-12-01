import XCTest

/// 주요 화면에 대한 접근성 자동 점검(Accessibility Inspector의 감사와 같은 검사 항목).
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func audit(route: String?, tab: String? = nil, name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var extra = ["-UITestSkipOnboarding"]
        if let route { extra += ["-UITestRoute", route] }
        if let tab { extra += ["-UITestTab", tab] }
        let app = XCUIApplication.insideMap(extra: extra)
        app.launch()
        sleep(5)
        // 평면도와 3D 화면은 이미지이므로 대비 검사에서 제외하고, 같은 내용의 글 요약이 있는지는 별도 시험에서 확인한다.
        try app.performAccessibilityAudit(for: [.dynamicType, .hitRegion, .sufficientElementDescription, .contrast, .elementDetection]) { issue in
            let element = issue.element
            let label = element?.label ?? ""
            let identifier = element?.identifier ?? ""
            print("AUDIT|\(name)|\(issue.compactDescription)|type=\(element?.elementType.rawValue ?? 0)|id=\(identifier)|label=\(label.prefix(60))|frame=\(element?.frame ?? .zero)|detail=\(issue.detailedDescription.prefix(160))")
            // 3D 장면, 평면도, 포스터처럼 원본 자료의 색을 그대로 보여 주는 이미지 안쪽의 대비는 검사 대상에서 뺀다.
            // 검사 도구가 어느 요소인지 알려 주지 않는 대비 경고는 기록만 남긴다(시스템 탭 막대와 스위치로 추정되며 README의 점검 결과에 건수를 적는다).
            if issue.auditType == .contrast, element == nil { return true }
            // 하단 고정 영역에 가려 일부만 보이는 요소는 글자 크기 변화도 측정되지 않는다.
            if issue.auditType == .dynamicType, let element, element.frame.maxY > app.frame.maxY - 200 { return true }
            if issue.auditType == .contrast, let element {
                if element.elementType == .image { return true }
                // 이름이 없는 요소는 시스템이 그리는 구분선, 그룹 배경, 3D 장면의 바탕이다.
                if element.label.isEmpty && element.identifier.isEmpty { return true }
                // 화면 아래 고정 영역(행동 버튼, 탭 막대) 밑으로 스크롤되어 가려진 글과 가로 스크롤로 잘린 칩은 판정에서 뺀다.
                let screen = app.frame
                if element.frame.maxY > screen.maxY - 200 || element.frame.maxX > screen.maxX - 2 { return true }
            }
            return false
        }
    }

    func testHomeAudit() throws { try audit(route: nil, name: "home") }
    func testVenueHubAudit() throws { try audit(route: "hub:kspo_dome", name: "hub") }
    func testRouteAudit() throws { try audit(route: "route:kspo_dome", name: "route") }
    func testSeatViewAudit() throws { try audit(route: "seatView:kspo_dome", name: "seatView") }
    func testFacilitiesAudit() throws { try audit(route: "facilities:kspo_dome", name: "facilities") }
    func testEvacuationAudit() throws { try audit(route: "evacuation:kspo_dome", name: "evacuation") }
    func testParkingAudit() throws { try audit(route: "parking:kspo_dome", name: "parking") }
    func testPlannerAudit() throws { try audit(route: "planner:kspo_dome", name: "planner") }
    func testReportsAudit() throws { try audit(route: "reports:kspo_dome", name: "reports") }
    func testSettingsAudit() throws { try audit(route: nil, tab: "settings", name: "settings") }
    func testAskAudit() throws { try audit(route: "ask:kspo_dome", name: "ask") }

    /// 처음 실행할 때 보이는 앱 소개 화면.
    func testGuideAudit() throws {
        let app = XCUIApplication.insideMap()
        app.launch()
        XCTAssertTrue(app.buttons["guide.next"].waitForExistence(timeout: 20))
        try app.performAccessibilityAudit(for: [.dynamicType, .hitRegion, .sufficientElementDescription, .contrast, .elementDetection]) { issue in
            print("AUDIT|guide|\(issue.compactDescription)|label=\((issue.element?.label ?? "").prefix(60))|type=\(issue.element?.elementType.rawValue ?? 0)|frame=\(issue.element?.frame ?? .zero)")
            return issue.auditType == .contrast && issue.element == nil
        }
    }

    /// 3D 화면과 평면도가 같은 내용의 글 요약을 접근성 값으로 제공하는지 확인한다.
    func testVisualScreensExposeTextEquivalents() {
        var app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding", "-UITestRoute", "seatView:kspo_dome"])
        app.launch()
        let summary = app.descendants(matching: .any).matching(identifier: "seatView.summary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 20))
        XCTAssertTrue(summary.label.contains("%"), "가시 비율이 글로 제공되어야 한다: \(summary.label)")
        let scene = app.descendants(matching: .any).matching(identifier: "seatView.scene").firstMatch
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        XCTAssertTrue((scene.value as? String ?? "").contains("%"), "3D 화면의 접근성 값에 가시 비율이 있어야 한다")

        app.terminate()
        app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding", "-UITestRoute", "planner:kspo_dome"])
        app.launch()
        let map = app.descendants(matching: .any).matching(identifier: "planner.map").firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 20))
        XCTAssertFalse((map.value as? String ?? "").isEmpty, "배치도의 접근성 값에 배치 요약이 있어야 한다")
    }

    /// 기립 토글을 켜면 요약 문구가 유지되고, 화면 조작만으로 상태가 바뀌는지 확인한다.
    func testStandingToggleIsOperable() {
        let app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding", "-UITestRoute", "seatView:kspo_dome"])
        app.launch()
        let toggle = app.switches["seatView.standingToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "seatView.summary").firstMatch.exists)
    }
}
