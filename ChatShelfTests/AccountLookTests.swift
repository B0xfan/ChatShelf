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
        XCTAssertEqual(WebAddress.phoneDigits(" +506 8734-9268 "), "50687349268")
        XCTAssertEqual(WebAddress.phoneDigits("+1 (555) 010.2030"), "15550102030")
        XCTAssertNil(WebAddress.phoneDigits("8734 9268"))      // no country code: never guessed
        XCTAssertNil(WebAddress.phoneDigits("+506 8734 9268 Ana"))
        XCTAssertNil(WebAddress.phoneDigits("+123"))
        XCTAssertNil(WebAddress.phoneDigits("+５０６８７３４９２６８"))  // full-width digits are not ASCII
        XCTAssertEqual(WebAddress.chat(phone: "50687349268").absoluteString, "https://web.whatsapp.com/send?phone=50687349268")
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://web.whatsapp.com.evil.test/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "http://web.whatsapp.com/")!))
        XCTAssertFalse(WebAddress.staysInApp(URL(string: "https://faq.whatsapp.com/")!))
    }
}
