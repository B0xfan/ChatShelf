import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class PersistenceTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ChatShelfTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testMissingFileGivesEmptyShelf() {
        let state = ShelfFile(directory: dir).load()
        XCTAssertEqual(state, ShelfState())
    }

    func testRoundTrip() throws {
        var state = ShelfState()
        let home = try state.book.add(name: "Home", kind: .personal)
        let shop = try state.book.add(name: "Surf Shop", kind: .business)
        state.book.select(home.id)
        state.book.setMuted(shop.id, true)
        state.book.setColor(home.id, .orange)
        state.quiet = true
        state.soundOn = false
        state.appearance = .dark
        state.pendingStoreRemovals = [UUID()]
        let file = ShelfFile(directory: dir)
        try file.save(state)
        XCTAssertEqual(file.load(), state)
        // Last used account comes back.
        XCTAssertEqual(file.load().book.selectedID, home.id)
    }

    func testSavesUnderApplicationSupportName() {
        XCTAssertEqual(ShelfFile(directory: dir).url.lastPathComponent, "accounts.json")
    }

    func testDamagedFileIsSetAsideNotLost() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = ShelfFile(directory: dir)
        try Data("not json".utf8).write(to: file.url)
        let state = file.load()
        XCTAssertEqual(state, ShelfState())
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("accounts.damaged-") }, "\(names)")
    }

    func testUnknownSelectionIsDroppedOnLoad() throws {
        var state = ShelfState()
        try state.book.add(name: "Home", kind: .personal)
        let file = ShelfFile(directory: dir)
        try file.save(state)
        var json = try String(contentsOf: file.url, encoding: .utf8)
        json = json.replacingOccurrences(of: state.book.selectedID!.uuidString, with: UUID().uuidString, options: [], range: json.range(of: "\"selectedID\" : \"\(state.book.selectedID!.uuidString)\""))
        try Data(json.utf8).write(to: file.url)
        let loaded = file.load()
        XCTAssertEqual(loaded.book.selectedID, loaded.book.accounts.first?.id)
    }

    func testOlderFileWithoutNewSettingsStillLoads() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = ShelfFile(directory: dir)
        let id = UUID(), store = UUID()
        let json = """
        {"book":{"accounts":[{"id":"\(id.uuidString)","name":"Home","kind":"personal","dataStoreID":"\(store.uuidString)"}]}}
        """
        try Data(json.utf8).write(to: file.url)
        let loaded = file.load()
        XCTAssertEqual(loaded.book.accounts.first?.dataStoreID, store)
        XCTAssertEqual(loaded.book.selectedID, id)
        XCTAssertTrue(loaded.notificationsOn)
        XCTAssertFalse(loaded.quiet)
        // Saved before Mute and Color existed: not muted, today's green.
        XCTAssertEqual(loaded.book.accounts.first?.name, "Home")
        XCTAssertEqual(loaded.book.accounts.first?.muted, false)
        XCTAssertNil(loaded.book.accounts.first?.color)
        // Saved before text size and the Settings window: actual size, menu bar icon and shortcut off, agents allowed.
        XCTAssertEqual(loaded.book.accounts.first?.zoom, 1)
        XCTAssertFalse(loaded.menuBarIcon)
        XCTAssertNil(loaded.shortcut)
        XCTAssertTrue(loaded.agentAccess)
    }

    func testTextSizeAndSettingsRoundTrip() throws {
        var state = ShelfState()
        let home = try state.book.add(name: "Home", kind: .personal)
        let shop = try state.book.add(name: "Surf Shop", kind: .business)
        state.book.setZoom(shop.id, 1.25)
        state.book.setZoom(home.id, 40) // out of range: kept at the largest step
        state.menuBarIcon = true
        state.agentAccess = false
        state.shortcut = KeyShortcut(keyCode: 13, modifiers: KeyShortcut.control | KeyShortcut.option, key: "w")
        let file = ShelfFile(directory: dir)
        try file.save(state)
        let loaded = file.load()
        XCTAssertEqual(loaded, state)
        XCTAssertEqual(loaded.book.account(shop.id)?.zoom, 1.25)
        XCTAssertEqual(loaded.book.account(home.id)?.zoom, 3)
        XCTAssertEqual(loaded.shortcut?.display, "⌃⌥W")
    }

    func testUnknownColorKeepsTheAccount() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = ShelfFile(directory: dir)
        let id = UUID(), store = UUID()
        let json = """
        {"book":{"accounts":[{"id":"\(id.uuidString)","name":"Home","kind":"personal","dataStoreID":"\(store.uuidString)","muted":true,"color":"pink"}]}}
        """
        try Data(json.utf8).write(to: file.url)
        let account = file.load().book.accounts.first
        XCTAssertEqual(account?.dataStoreID, store)
        XCTAssertEqual(account?.muted, true)
        XCTAssertNil(account?.color)
    }
}
