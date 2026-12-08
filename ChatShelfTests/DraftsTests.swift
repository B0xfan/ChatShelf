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
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hi", "lastFromMe": false]]))
        XCTAssertTrue(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "Hello?", "lastFromMe": false]]))
        XCTAssertFalse(DraftQueue.newerInList(ana, rows: [["name": "Ana", "preview": "On my way", "lastFromMe": true]]))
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

    func testTheirMessagesSinceJohnsLastReplyAndTheirEnglish() throws {
        let chat: [[String: Any]] = [["fromMe": false, "text": "Old", "time": "9:00, 12/7/2026"],
                                     ["fromMe": true, "text": "Hi from John", "time": "9:10, 12/7/2026"],
                                     ["fromMe": false, "text": "¿Me puede guardar una tabla para el sábado?", "time": "9:02, 12/7/2026"],
                                     ["fromMe": false, "text": "[photo]", "time": "9:03"],
                                     ["fromMe": false, "text": "Gracias", "time": "9:04, 12/7/2026"]]
        XCTAssertEqual(DraftQueue.sinceMyLast(chat).count, 3)
        XCTAssertThrowsError(try DraftQueue.theirMessages(chat, english: nil), "Spanish with no English is refused")
        let one = try DraftQueue.theirMessages(chat, english: "Can you keep a board for Saturday?")
        XCTAssertEqual(one.messages.map(\.english), ["Can you keep a board for Saturday?", nil, nil], "one line goes to the one message not in English")
        XCTAssertEqual(one.messages.map(\.time), ["9:02", "9:03", "9:04"])
        let each = try DraftQueue.theirMessages(chat, english: #"["Keep a board?", null, "Thanks"]"#)
        XCTAssertEqual(each.messages.map(\.english), ["Keep a board?", nil, "Thanks"])
        XCTAssertThrowsError(try DraftQueue.theirMessages(chat, english: #"["a", "b"]"#), "two lines for three messages, one foreign")
        XCTAssertThrowsError(try DraftQueue.theirMessages(chat, english: #"["", "b", "c"]"#), "the foreign one left empty")
        let english = [["fromMe": false, "text": "Thanks, see you", "time": "9:00"], ["fromMe": false, "text": "ok", "time": "9:01"]]
        XCTAssertEqual(try DraftQueue.theirMessages(english, english: nil).messages.count, 2)
        XCTAssertEqual(try DraftQueue.theirMessages(english, english: "All good").english, "All good", "one line for several covers them all")
    }

    func testEnglishCheckLeavesShortAndMixedTextAlone() {
        XCTAssertTrue(AgentText.clearlyNotEnglish("¿Cuándo puede pasar a recoger la tabla mañana?"))
        XCTAssertFalse(AgentText.clearlyNotEnglish("Hi! Your listing is up on Playa Pages. Have a good evening!"))
        for short in ["ok", "Está bien", "Gracias 🙏", "👍👍", "https://playapages.com/l/melanie-babysitting", "[voice note 0:19]", "3KAMM3"] {
            XCTAssertFalse(AgentText.clearlyNotEnglish(short), short)
        }
        XCTAssertFalse(AgentText.clearlyNotEnglish("Hi, your listing on Playa Pages is confirmed. Open this link to edit it.\nHola, su anuncio en Playa Pages está confirmado. Abra este enlace para editarlo."),
                       "John's bilingual messages have English in them")
    }

    func testSignInLinksAreHiddenFromAgents() {
        let token = "https://playapages.com/me/in?t=0123456789abcdef0123456789abcdef"
        let answer: [String: Any] = ["chats": [["preview": "Open this link: \(token)\u{202c}", "unread": 0]], "draft": "www.playapages.com/me/in?x=1&t=ABCDEF0123456789ABCD"]
        let hidden = String(decoding: (try? JSONSerialization.data(withJSONObject: AgentText.hidingSignInLinks(answer))) ?? Data(), as: UTF8.self)
        XCTAssertFalse(hidden.contains("0123456789"), hidden)
        XCTAssertFalse(hidden.contains("ABCDEF"), hidden)
        XCTAssertTrue(hidden.contains("Open this link: [sign-in link hidden]"), hidden)
        XCTAssertEqual(AgentText.hidingSignInLinks("https://playapages.com/l/allure-nails?t=0123456789abcdef0123") as? String,
                       "https://playapages.com/l/allure-nails?t=0123456789abcdef0123", "only the sign-in page's token")
    }

    func testLinksAlreadySentAreMarked() {
        let chat: [[String: Any]] = [["fromMe": true, "text": "Claim it: https://playapages.com/claim/allure-nails/ Thanks", "time": "14:46, 12/7/2026"],
                                     ["fromMe": false, "text": "https://evil.example/x", "time": "14:50, 12/7/2026"],
                                     ["fromMe": true, "text": "Hola", "time": "14:52, 12/7/2026"]]
        let john = DraftQueue.johnsSide(chat)
        XCTAssertEqual(john.lastReply, "14:52")
        XCTAssertEqual(john.links, ["playapages.com/claim/allure-nails": "14:46"], "only John's own links")
        var draft = Draft(time: Date(), account: UUID(), chat: "Ana", text: "See www.playapages.com/claim/allure-nails and https://playapages.com/l/allure-nails",
                          johnLinks: john.links, agent: "Claude")
        XCTAssertEqual(DraftQueue.replyLinks(draft), [ReplyLink(shown: "/claim/allure-nails", sentAt: "14:46"), ReplyLink(shown: "/l/allure-nails")])
        draft.text = "No links"
        XCTAssertEqual(DraftQueue.replyLinks(draft), [])
        XCTAssertEqual(DraftQueue.listingLink("allure-nails")?.absoluteString, "https://playapages.com/l/allure-nails")
        XCTAssertNil(DraftQueue.listingLink("../admin"))
    }

    func testHelperTextIsOneClippedLine() {
        XCTAssertEqual(DraftQueue.helperLine("Allure\nNails\u{0007}\u{202E}x", max: 80), "Allure Nails x")
        XCTAssertEqual(DraftQueue.helperLine(String(repeating: "a", count: 100), max: 10), "aaaaaaaaa…")
        XCTAssertNil(DraftQueue.helperLine(" \n ", max: 10))
    }

    func testAwayMessageIsNotJohnsReply() {
        let chat: [[String: Any]] = [["fromMe": true, "text": "Welcome", "time": "9:00, 12/7/2026"],
                                     ["fromMe": false, "text": "Can you list me?", "time": "14:36, 12/7/2026"],
                                     ["fromMe": true, "text": "Away message", "time": "14:36, 12/7/2026"],
                                     ["fromMe": true, "text": "Greeting", "time": "14:37, 12/7/2026"],
                                     ["fromMe": false, "text": "Please", "time": "14:40, 12/7/2026"]]
        XCTAssertEqual(DraftQueue.sinceMyLast(chat).map { $0["text"] as? String }, ["Can you list me?", "Please"])
        XCTAssertEqual(DraftQueue.johnsSide(chat).lastReply, "9:00")
        var replied = chat
        replied.append(["fromMe": true, "text": "Done!", "time": "14:50, 12/7/2026"])
        XCTAssertEqual(DraftQueue.sinceMyLast(replied).count, 0)
        XCTAssertEqual(DraftQueue.minute("3:05 p.m."), 15 * 60 + 5)
        XCTAssertEqual(DraftQueue.minute("12:30 am"), 30)
        XCTAssertEqual(DraftQueue.minute("12:30"), 750)
        let later: [[String: Any]] = [["fromMe": false, "text": "Hi?", "time": "14:36, 12/7/2026"],
                                      ["fromMe": true, "text": "Away", "time": "14:36, 12/7/2026"],
                                      ["fromMe": true, "text": "John's own answer", "time": "15:10, 12/7/2026"]]
        XCTAssertEqual(DraftQueue.sinceMyLast(later).count, 0, "John replied himself after the away message")
        let nextDay: [[String: Any]] = [["fromMe": false, "text": "Hi?", "time": "14:36, 12/6/2026"],
                                        ["fromMe": true, "text": "Answer", "time": "14:36, 12/7/2026"]]
        XCTAssertEqual(DraftQueue.sinceMyLast(nextDay).count, 0, "a reply the next day at the same time is a reply")
    }

    func testOlderSavedDraftsStillLoad() throws {
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","time":0,"account":"6F9619FF-8B86-D011-B42D-00C04FC964FE","chat":"Ana","text":"Hi","theirText":"Hello","agent":"Claude","stale":false,"editedByJohn":false}]"#
        let drafts = try JSONDecoder().decode([Draft].self, from: Data(old.utf8))
        XCTAssertEqual(drafts.first?.chat, "Ana")
        XCTAssertEqual(drafts.first?.theirMessages, [])
    }

    func testPhoneNumbers() {
        XCTAssertEqual(DraftQueue.phone("+50687349268"), "+506 8734 9268")
        XCTAssertEqual(DraftQueue.phone("+34643976850"), "+34643976850")
        XCTAssertEqual(DraftQueue.englishList(" One "), ["One"])
        XCTAssertEqual(DraftQueue.englishList(nil), [])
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
