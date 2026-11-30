import XCTest

/// 홈 화면에 주차 위젯을 올려 실제로 표시되는지 확인한다. 홈 화면 편집 UI는 iOS 판마다 달라질 수 있어 실패할 수 있다.
final class WidgetTests: XCTestCase {
    func testAddParkingWidgetToHomeScreen() {
        let app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding"])
        app.launch()
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(1)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var notes: [String] = []
        func tapFirst(_ names: [String], timeout: TimeInterval = 4) -> Bool {
            for name in names {
                let button = springboard.buttons[name].firstMatch
                if button.waitForExistence(timeout: timeout) { button.tap(); return true }
                let text = springboard.staticTexts[name].firstMatch
                if text.exists { text.tap(); return true }
            }
            return false
        }
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 1.6)
        notes.append("edit=\(tapFirst(["편집", "Edit"]))")
        notes.append("add=\(tapFirst(["위젯 추가", "Add Widget"]))")
        sleep(2)
        let search = springboard.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("문 안쪽")
            notes.append("search=true")
        } else { notes.append("search=false") }
        sleep(2)
        let cell = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "문 안쪽 지도")).firstMatch
        if cell.waitForExistence(timeout: 5) { cell.tap(); notes.append("cell=true") } else { notes.append("cell=false") }
        sleep(2)
        // 위젯 상세 화면 아래쪽의 "위젯 추가" 버튼. 같은 이름의 메뉴 항목과 구분하기 위해 좌표로 누른다.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.905)).tap()
        notes.append("confirm=tapped")
        sleep(2)
        notes.append("done=\(tapFirst(["완료", "Done"]))")
        sleep(6)
        let widget = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "올림픽공원 주차", "Olympic Park parking")).firstMatch
        notes.append("widgetVisible=\(widget.waitForExistence(timeout: 8)) label=\(widget.exists ? widget.label : "")")
        sleep(3)
        XCTAssertTrue(widget.exists, notes.joined(separator: " ## "))
    }
}
