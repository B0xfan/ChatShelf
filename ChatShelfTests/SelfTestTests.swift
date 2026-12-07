#if canImport(AppKit) && canImport(WebKit)
import XCTest
@testable import ChatShelf

/// Runs the app's built-in self-test (fake pages, throwaway stores) as part of the cloud tests.
@MainActor
final class SelfTestTests: XCTestCase {
    func testBuiltInSelfTestPasses() async {
        let report = await SelfTest.run()
        let attachment = XCTAttachment(string: report.text)
        attachment.name = "selftest.txt"
        attachment.lifetime = .keepAlways
        add(attachment)
        print(report.text)
        XCTAssertTrue(report.passed, report.lines.filter { $0.hasPrefix("FAIL") }.joined(separator: "\n"))
    }

    func testTestRunsNeverUseTheRealShelfFile() {
        XCTAssertEqual(RunMode.current, .test)
        XCTAssertNotEqual(RunMode.testFile().directory, ShelfFile.standard().directory)
    }
}

/// Off-screen screenshots of every state, kept with the test results.
@MainActor
final class ShotTests: XCTestCase {
    func testScreenshotsOfEveryState() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ChatShelf-shots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let written = await Shots.run(into: dir)
        for url in written {
            let attachment = XCTAttachment(contentsOfFile: url)
            attachment.name = url.lastPathComponent
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let names = Set(written.map { $0.deletingPathExtension().lastPathComponent })
        for state in ["empty", "one-account", "load-failed", "accounts", "add-sheet", "unread-badges", "quiet-on", "rename-sheet", "remove-confirm",
                      "chats-hidden", "drafts", "drafts-empty", "settings-general", "settings-notifications", "settings-agents", "agent-activity"] {
            for look in ["light", "dark"] {
                XCTAssertTrue(names.contains("\(state)-\(look)"), "missing \(state)-\(look)")
            }
        }
    }
}
#endif
