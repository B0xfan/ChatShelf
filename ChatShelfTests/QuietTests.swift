import XCTest
#if canImport(ChatShelfCore)
@testable import ChatShelfCore // box-only check of the core files
#else
@testable import ChatShelf
#endif

final class QuietTests: XCTestCase {
    func testNotificationsShowByDefault() {
        let state = ShelfState()
        XCTAssertFalse(state.quiet)
        XCTAssertTrue(state.notificationsOn)
        XCTAssertTrue(NotificationGate.shouldPost(state))
    }

    func testQuietMutesEverything() {
        var state = ShelfState()
        state.quiet = true
        XCTAssertFalse(NotificationGate.shouldPost(state))
        state.soundOn = true
        XCTAssertFalse(NotificationGate.shouldPlaySound(state))
    }

    func testNotificationsOffMutesEvenWhenNotQuiet() {
        var state = ShelfState()
        state.notificationsOn = false
        XCTAssertFalse(NotificationGate.shouldPost(state))
    }

    func testSoundFollowsItsOwnSwitch() {
        var state = ShelfState()
        state.soundOn = false
        XCTAssertTrue(NotificationGate.shouldPost(state))
        XCTAssertFalse(NotificationGate.shouldPlaySound(state))
        state.soundOn = true
        XCTAssertTrue(NotificationGate.shouldPlaySound(state))
    }

    func testQuietStaysOnAfterRestart() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var state = ShelfState()
        state.quiet = true
        try ShelfFile(directory: dir).save(state)
        XCTAssertTrue(ShelfFile(directory: dir).load().quiet)
    }

    func testWebMessageIsReadSafely() {
        let message = WebNotification(body: ["title": "Ana", "body": "Hola", "tag": "x"])
        XCTAssertEqual(message?.title, "Ana")
        XCTAssertEqual(message?.body, "Hola")
        XCTAssertNil(WebNotification(body: "nonsense"))
        XCTAssertNil(WebNotification(body: ["title": 4]))
        let long = WebNotification(body: ["title": String(repeating: "a", count: 5000), "body": String(repeating: "b", count: 5000)])
        XCTAssertLessThanOrEqual(long?.title.count ?? 0, WebNotification.maxLength)
        XCTAssertLessThanOrEqual(long?.body.count ?? 0, WebNotification.maxLength)
    }
}
