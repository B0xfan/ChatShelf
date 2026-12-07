import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class DraftsTests: XCTestCase {
    private func draft(_ chat: String, account: UUID, preview: String? = "Hi") -> Draft {
        Draft(time: Date(), account: account, chat: chat, text: "Reply", agent: "Claude", preview: preview)
    }

    func testNewerDraftForTheSameChatReplacesTheOlder() {
        let home = UUID(), shop = UUID()
        let old = [draft("Ana", account: home), draft("Ana", account: shop)]
        let newer = draft("Ana", account: home)
        let added = DraftQueue.adding(newer, to: old)
        XCTAssertTrue(added.replaced)
        XCTAssertEqual(added.drafts.map(\.id), [newer.id, old[1].id])
        XCTAssertFalse(DraftQueue.adding(draft("Leo", account: home), to: old).replaced)
    }

    func testNewerMessageIsTheirsNotJohns() {
        let ana = draft("Ana", account: UUID())
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hi", "mine": false]]))
        XCTAssertTrue(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hello?", "mine": false]]))
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "On my way", "mine": true]]))
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Leo", "preview": "Hello?"]]))
    }

    func testTimesAndSaving() throws {
        XCTAssertEqual(DraftQueue.shortTime("16:05, 12/7/2026"), "16:05")
        XCTAssertEqual(DraftQueue.key(["time": "16:05, 12/7/2026", "text": "Hi"]), "16:05, 12/7/2026|Hi")
        XCTAssertNil(DraftQueue.key(nil))
        let file = ShelfFile(directory: FileManager.default.temporaryDirectory.appendingPathComponent("ChatShelfTests-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: file.directory) }
        let saved = [draft("Ana", account: UUID())]
        try file.saveDrafts(saved)
        XCTAssertEqual(file.loadDrafts(), saved)
        try Data("not json".utf8).write(to: file.draftsURL)
        XCTAssertEqual(file.loadDrafts(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.draftsURL.path), "a damaged file is set aside, not overwritten")
    }
}
