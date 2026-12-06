import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class UnreadCountTests: XCTestCase {
    func testReadsCountFromTitle() {
        XCTAssertEqual(UnreadCount.fromTitle("(3) WhatsApp"), 3)
        XCTAssertEqual(UnreadCount.fromTitle("(12) WhatsApp Business"), 12)
        XCTAssertEqual(UnreadCount.fromTitle("  (1) WhatsApp"), 1)
        XCTAssertEqual(UnreadCount.fromTitle("(250) WhatsApp"), 250)
    }

    func testNoCountIsZero() {
        XCTAssertEqual(UnreadCount.fromTitle("WhatsApp"), 0)
        XCTAssertEqual(UnreadCount.fromTitle(""), 0)
        XCTAssertEqual(UnreadCount.fromTitle(nil), 0)
        XCTAssertEqual(UnreadCount.fromTitle("(0) WhatsApp"), 0)
    }

    func testIgnoresNumbersThatAreNotALeadingBadge() {
        XCTAssertEqual(UnreadCount.fromTitle("WhatsApp (3)"), 0)
        XCTAssertEqual(UnreadCount.fromTitle("(abc) WhatsApp"), 0)
        XCTAssertEqual(UnreadCount.fromTitle("3 WhatsApp"), 0)
        XCTAssertEqual(UnreadCount.fromTitle("(-2) WhatsApp"), 0)
    }

    func testHugeNumbersDoNotCrash() {
        XCTAssertEqual(UnreadCount.fromTitle("(99999999999999999999999) WhatsApp"), UnreadCount.cap)
    }

    func testDockBadge() {
        XCTAssertNil(UnreadCount.dockBadge(total: 0))
        XCTAssertEqual(UnreadCount.dockBadge(total: 11), "11")
        XCTAssertEqual(UnreadCount.dockBadge(total: 1200), "999+")
    }

    func testTotalAddsOnlyAccountsStillOnTheShelf() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        let b = try book.add(name: "B", kind: .business)
        let gone = UUID()
        XCTAssertEqual(UnreadCount.total([a.id: 3, b.id: 6, gone: 40], in: book), 9)
    }

    func testSidebarBadgeText() {
        XCTAssertNil(UnreadCount.badgeText(0))
        XCTAssertEqual(UnreadCount.badgeText(6), "6")
        XCTAssertEqual(UnreadCount.badgeText(150), "99+")
    }

    func testHeaderText() {
        XCTAssertNil(UnreadCount.headerText(0))
        XCTAssertEqual(UnreadCount.headerText(1), "1 unread")
        XCTAssertEqual(UnreadCount.headerText(3), "3 unread")
    }

    func testNextUnreadSkipsAccountsWithoutUnreadAndWraps() throws {
        var book = AccountBook()
        let home = try book.add(name: "Home", kind: .personal)
        let shop = try book.add(name: "Surf Shop", kind: .business)
        let family = try book.add(name: "Family", kind: .personal)
        let counts = [home.id: 3, shop.id: 0, family.id: 12]
        // The mockup: unread in Home and Family, pressing ⌥⌘↓ goes Home, Family, Home.
        XCTAssertEqual(UnreadCount.nextUnread(after: home.id, step: 1, counts: counts, in: book), family.id)
        XCTAssertEqual(UnreadCount.nextUnread(after: family.id, step: 1, counts: counts, in: book), home.id)
        XCTAssertEqual(UnreadCount.nextUnread(after: home.id, step: -1, counts: counts, in: book), family.id)
        XCTAssertEqual(UnreadCount.nextUnread(after: shop.id, step: -1, counts: counts, in: book), home.id)
        XCTAssertEqual(UnreadCount.nextUnread(after: nil, step: 1, counts: counts, in: book), home.id)
        XCTAssertNil(UnreadCount.nextUnread(after: home.id, step: 1, counts: [:], in: book))
    }

    func testTextSizeSteps() {
        XCTAssertEqual(TextSize.bigger(1), 1.15)
        XCTAssertEqual(TextSize.smaller(1), 0.85)
        XCTAssertEqual(TextSize.bigger(3), 3)
        XCTAssertEqual(TextSize.smaller(0.5), 0.5)
        XCTAssertEqual(TextSize.bigger(1.2), 1.25) // a size between steps goes to the next step
        XCTAssertEqual(TextSize.clamp(.nan), 1)
    }
}
