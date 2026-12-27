import XCTest
@testable import LurchCore

final class RestartTests: XCTestCase {
    func testChromeGoesBackWhereItWas() {
        XCTAssertTrue(RestartPolicy.comesBackInFront(wasInFront: true, sinceTouch: 1200, sinceAsked: 2))
        XCTAssertFalse(RestartPolicy.comesBackInFront(wasInFront: false, sinceTouch: 1200, sinceAsked: 2))
    }

    func testNotOverSomeoneWhoCameBack() {
        XCTAssertFalse(RestartPolicy.comesBackInFront(wasInFront: true, sinceTouch: 1, sinceAsked: 2))
    }
}
