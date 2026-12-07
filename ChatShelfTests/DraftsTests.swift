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
        XCTAssertEqual(added?.replaced, true)
        XCTAssertEqual(added?.drafts.map(\.id), [newer.id, old[1].id])
        XCTAssertEqual(DraftQueue.adding(draft("Leo", account: home), to: old)?.replaced, false)
    }

    func testDraftJohnChangedOrIsEditingIsNeverReplaced() {
        let home = UUID()
        var edited = draft("Ana", account: home)
        edited.editedByJohn = true
        XCTAssertNil(DraftQueue.adding(draft("Ana", account: home), to: [edited]))
        let open = draft("Ana", account: home)
        XCTAssertNil(DraftQueue.adding(draft("Ana", account: home), to: [open], editing: open.id))
        XCTAssertNotNil(DraftQueue.adding(draft("Leo", account: home), to: [edited], editing: open.id))
    }

    func testNewerMessageIsTheirsNotJohns() {
        let ana = draft("Ana", account: UUID())
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hi", "mine": false]]))
        XCTAssertTrue(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hello?", "mine": false]]))
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "On my way", "mine": true]]))
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Leo", "preview": "Hello?"]]))
        XCTAssertFalse(DraftQueue.newerInList(draft("Ana", account: UUID(), preview: nil), rows: [["name": "Ana", "preview": "Hello?"]]))
    }

    func testNoteLinksOnlyToPlayaPages() {
        XCTAssertNotNil(DraftQueue.allowedLink("https://playapages.com/admin"))
        XCTAssertNotNil(DraftQueue.allowedLink("https://www.playapages.com/claim/1"))
        for bad in ["http://playapages.com/admin", "https://playapages.com.evil.example/", "https://evil.example/playapages.com",
                    "https://user@playapages.com/", "javascript:alert(1)", "playapages.com"] {
            XCTAssertNil(DraftQueue.allowedLink(bad), bad)
        }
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
