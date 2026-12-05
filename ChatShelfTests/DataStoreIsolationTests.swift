import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class DataStoreIsolationTests: XCTestCase {
    func testEveryAccountGetsItsOwnDataStore() throws {
        var book = AccountBook()
        for (index, kind) in [AccountKind.personal, .business, .personal, .business, .business].enumerated() {
            try book.add(name: "Account \(index)", kind: kind)
        }
        let ids = book.accounts.map(\.dataStoreID)
        XCTAssertEqual(Set(ids).count, ids.count, "two accounts would share a login")
    }

    func testTwoAccountsWithTheSameNameAndKindStillGetSeparateStores() throws {
        var book = AccountBook()
        let one = try book.add(name: "Shop", kind: .business)
        let two = try book.add(name: "Shop", kind: .business)
        XCTAssertNotEqual(one.id, two.id)
        XCTAssertNotEqual(one.dataStoreID, two.dataStoreID)
    }

    func testRenameAndKindChangeKeepTheSameStore() throws {
        var book = AccountBook()
        let account = try book.add(name: "Home", kind: .personal)
        try book.rename(account.id, to: "Casa")
        book.setKind(account.id, to: .business)
        XCTAssertEqual(book.account(account.id)?.dataStoreID, account.dataStoreID)
    }

    func testRemovedStoreIsNeverReusedByANewAccount() throws {
        var book = AccountBook()
        let old = try book.add(name: "Old", kind: .personal)
        _ = book.remove(old.id)
        let fresh = try book.add(name: "Old", kind: .personal)
        XCTAssertNotEqual(fresh.dataStoreID, old.dataStoreID)
    }

    func testStoresSurviveSaveAndLoad() throws {
        var book = AccountBook()
        try book.add(name: "Home", kind: .personal)
        try book.add(name: "Shop", kind: .business)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = ShelfFile(directory: dir)
        try file.save(ShelfState(book: book))
        let loaded = file.load()
        XCTAssertEqual(loaded.book.accounts.map(\.dataStoreID), book.accounts.map(\.dataStoreID))
    }
}
