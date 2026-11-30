import XCTest

extension XCUIApplication {
    /// 한국어 화면, 메모리 저장소, 초기 상태로 실행한다.
    static func insideMap(language: String = "ko", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestInMemoryStore", "-UITestResetState",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ko" ? "ko_KR" : "en_US"] + extra
        return app
    }
}

extension XCUIElement {
    @discardableResult
    func waitAndTap(timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard waitForExistence(timeout: timeout) else {
            XCTFail("요소를 찾지 못했습니다: \(self)", file: file, line: line)
            return false
        }
        if !isHittable { scrollIntoView() }
        tap()
        return true
    }

    /// 화면 밖에 있는 요소가 보일 때까지 위로 민다.
    func scrollIntoView(in app: XCUIApplication = XCUIApplication(), maxSwipes: Int = 12) {
        var swipes = 0
        while !isHittable && swipes < maxSwipes {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
    }
}
