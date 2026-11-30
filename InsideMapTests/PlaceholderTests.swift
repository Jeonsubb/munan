import XCTest
@testable import InsideMap

final class PlaceholderTests: XCTestCase {
    func testAppConfigTreatsUnsetBuildVariablesAsMissing() {
        XCTAssertNil(AppConfig().parkingAPIKey)
    }
}
