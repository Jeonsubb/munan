import XCTest

/// 새 공연 알림의 전체 흐름: 공연장 알림 켜기 → 새 공연이 데이터에 나타남 → 알림 도착 → 알림을 눌러 공연 상세 → 예매 버튼.
/// "-UITestSimulateNewTicket"는 번들 샘플의 실제 공연 하나를 첫 조회에서 빼 두었다가 새로 고침 때 나타나게 한다.
final class TicketAlertTests: XCTestCase {
    func testNewPerformanceNotificationOpensBookingPage() {
        let app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding", "-UITestSimulateNewTicket"])
        app.launch()
        func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        element("home.filter.kspo_dome").waitAndTap(timeout: 30)
        let toggle = app.switches["home.ticketAlert"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if toggle.switches.firstMatch.exists { toggle.switches.firstMatch.tap() } else { toggle.tap() }
        for title in ["허용", "Allow"] where springboard.buttons[title].waitForExistence(timeout: 3) {
            springboard.buttons[title].tap()
            break
        }
        XCTAssertEqual(toggle.value as? String, "1")
        sleep(1)

        // 앱이 다시 활성화될 때마다 목록을 새로 받아 새 공연을 확인한다.
        // 알림 권한 창이 닫히면서 이미 확인이 실행되었을 수 있으므로 먼저 기다려 보고, 없으면 앱을 나갔다가 돌아온다.
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "새 공연:")).firstMatch
        if !banner.waitForExistence(timeout: 5) {
            XCUIDevice.shared.press(.home)
            sleep(2)
            app.activate()
        }
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "새 공연 알림이 도착하지 않았습니다")
        banner.tap()

        let booking = element("detail.openBooking")
        XCTAssertTrue(booking.waitForExistence(timeout: 15), "알림을 누르면 예매 버튼이 있는 공연 상세가 열려야 합니다")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "BLAZE")).firstMatch.exists)
    }
}
