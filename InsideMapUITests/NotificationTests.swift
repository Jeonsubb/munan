import XCTest

/// 로컬 알림이 실제로 도착하는지 확인한다(설정의 "알림 미리 받아 보기"는 예매한 공연의 알림 문구를 몇 초 뒤에 보낸다).
final class NotificationTests: XCTestCase {
    func testPreviewNotificationArrives() {
        let app = XCUIApplication.insideMap(extra: ["-UITestSkipOnboarding"])
        app.launch()
        func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

        // 공연 하나를 예매한 공연으로 표시한다.
        element("home.filter.kspo_dome").waitAndTap(timeout: 30)
        element("home.week.jump").waitAndTap()
        element("home.performance.en-B046-8006").waitAndTap()
        element("detail.bookButton").waitAndTap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["허용", "Allow"] where springboard.buttons[title].waitForExistence(timeout: 3) {
            springboard.buttons[title].tap()
            break
        }
        XCTAssertTrue(element("detail.bookingMessage").waitForExistence(timeout: 10))

        // 설정에서 알림 문구를 미리 받아 본다.
        app.tabBars.buttons.element(boundBy: 4).tap()
        let preview = element("settings.previewNotification")
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        while !preview.isHittable { app.swipeUp(velocity: 600) }
        Thread.sleep(forTimeInterval: 0.5)
        preview.tap()

        // 앱이 앞에 있어도 배너로 표시하도록 했으므로, 몇 초 안에 알림 배너가 나타나야 한다.
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "오늘 공연", "BLAZE")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 15), "알림 배너가 나타나지 않았습니다")
        XCTAssertFalse(banner.label.contains("0시 이전"), "쓸모없는 추천 시각이 알림에 들어가면 안 된다: \(banner.label)")
    }
}
