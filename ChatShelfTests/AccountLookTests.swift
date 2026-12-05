import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class AccountLookTests: XCTestCase {
    func testKindLabels() {
        XCTAssertEqual(AccountKind.personal.label, "Personal")
        XCTAssertEqual(AccountKind.business.label, "Business")
        XCTAssertEqual(AccountKind.allCases, [.personal, .business])
    }

    func testLetterBadgeIsAPlainW() {
        // A plain letter, never an official logo.
        XCTAssertEqual(AccountKind.personal.badgeLetter, "W")
        XCTAssertEqual(AccountKind.business.badgeLetter, "W")
    }

    func testOnlyWhatsAppPagesStayInTheWindow() {
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com/")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com/send?phone=1")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "blob:https://web.whatsapp.com/abc")!))
        XCTAssertTrue(WebAddress.staysInApp(URL(string: "about:blank")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://example.com/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com.evil.test/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "http://web.whatsapp.com/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://faq.whatsapp.com/")!))
    }
}
