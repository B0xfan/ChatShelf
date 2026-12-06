import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class AccountBookTests: XCTestCase {
    func testStartsEmpty() {
        let book = AccountBook()
        XCTAssertTrue(book.accounts.isEmpty)
        XCTAssertNil(book.selectedID)
        XCTAssertNil(book.selected)
    }

    func testAddKeepsOrderKindAndSelectsNewAccount() throws {
        var book = AccountBook()
        let home = try book.add(name: "Home", kind: .personal)
        let shop = try book.add(name: "Surf Shop", kind: .business)
        XCTAssertEqual(book.accounts.map(\.name), ["Home", "Surf Shop"])
        XCTAssertEqual(home.kind, .personal)
        XCTAssertEqual(shop.kind, .business)
        XCTAssertEqual(book.selectedID, shop.id)
    }

    func testAddTrimsNameAndRefusesEmpty() throws {
        var book = AccountBook()
        let account = try book.add(name: "  Family \n", kind: .personal)
        XCTAssertEqual(account.name, "Family")
        XCTAssertThrowsError(try book.add(name: "   ", kind: .business)) { error in
            XCTAssertEqual(error as? AccountBook.Problem, .emptyName)
        }
        XCTAssertEqual(book.accounts.count, 1)
    }

    func testNameIsCappedAtSidebarLength() throws {
        var book = AccountBook()
        let account = try book.add(name: String(repeating: "x", count: 80), kind: .personal)
        XCTAssertEqual(account.name.count, AccountBook.maxNameLength)
    }

    func testRename() throws {
        var book = AccountBook()
        let account = try book.add(name: "Home", kind: .personal)
        try book.rename(account.id, to: " Casa ")
        XCTAssertEqual(book.account(account.id)?.name, "Casa")
        XCTAssertThrowsError(try book.rename(account.id, to: ""))
        XCTAssertEqual(book.account(account.id)?.name, "Casa")
    }

    func testChangeKind() throws {
        var book = AccountBook()
        let account = try book.add(name: "Rentals", kind: .personal)
        book.setKind(account.id, to: .business)
        XCTAssertEqual(book.account(account.id)?.kind, .business)
    }

    func testRemoveReturnsItsDataStoreAndMovesSelection() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        let b = try book.add(name: "B", kind: .business)
        let c = try book.add(name: "C", kind: .personal)
        book.select(b.id)
        let removed = book.remove(b.id)
        XCTAssertEqual(removed?.dataStoreID, b.dataStoreID)
        XCTAssertEqual(book.accounts.map(\.id), [a.id, c.id])
        // The next account down takes its place.
        XCTAssertEqual(book.selectedID, c.id)
        _ = book.remove(c.id)
        XCTAssertEqual(book.selectedID, a.id)
        _ = book.remove(a.id)
        XCTAssertNil(book.selectedID)
        XCTAssertNil(book.remove(a.id))
    }

    func testRemovingAnUnselectedAccountKeepsSelection() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        let b = try book.add(name: "B", kind: .business)
        book.select(a.id)
        _ = book.remove(b.id)
        XCTAssertEqual(book.selectedID, a.id)
    }

    func testSelectIgnoresUnknownID() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        book.select(UUID())
        XCTAssertEqual(book.selectedID, a.id)
    }

    func testMove() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        let b = try book.add(name: "B", kind: .personal)
        let c = try book.add(name: "C", kind: .personal)
        book.move(c.id, to: a.id)
        XCTAssertEqual(book.accounts.map(\.id), [c.id, a.id, b.id])
        // Moving down lands below the target, as the drag's green line shows.
        book.move(c.id, to: a.id)
        XCTAssertEqual(book.accounts.map(\.id), [a.id, c.id, b.id])
        book.move(a.id, to: b.id)
        XCTAssertEqual(book.accounts.map(\.id), [c.id, b.id, a.id])
        book.move(a.id, to: UUID())
        XCTAssertEqual(book.accounts.map(\.id), [c.id, b.id, a.id])
    }

    func testNeighborsStopAtTheEnds() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        let b = try book.add(name: "B", kind: .personal)
        XCTAssertNil(book.neighbor(of: a.id, -1))
        XCTAssertEqual(book.neighbor(of: a.id, 1), b.id)
        XCTAssertEqual(book.neighbor(of: b.id, -1), a.id)
        XCTAssertNil(book.neighbor(of: b.id, 1))
    }

    func testMuteAndColor() throws {
        var book = AccountBook()
        let a = try book.add(name: "A", kind: .personal)
        XCTAssertFalse(a.muted)
        XCTAssertNil(a.color)
        book.setMuted(a.id, true)
        book.setColor(a.id, .purple)
        XCTAssertEqual(book.account(a.id)?.muted, true)
        XCTAssertEqual(book.account(a.id)?.color, .purple)
        book.setColor(a.id, nil)
        XCTAssertNil(book.account(a.id)?.color)
        XCTAssertEqual(AccountColor.allCases.map(\.label), ["Green", "Teal", "Blue", "Purple", "Orange", "Graphite"])
    }
}
