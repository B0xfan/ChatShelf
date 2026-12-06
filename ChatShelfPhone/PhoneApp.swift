import SwiftUI

@main
struct ChatShelfPhoneApp: App {
    @StateObject private var model = PhoneModel(
        mode: RunMode.current,
        file: RunMode.current == .test ? RunMode.testFile() : .standard(),
        notifier: Notifier(live: RunMode.current == .real))
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            PhoneRoot(model: model)
                .task {
                    await model.start()
                    await PhoneSelfTest.runIfAsked(model)
                    // --layout-report: for 5 minutes, writes the pages' sizes (no chat text) to the app's Documents folder
                    // every 10 seconds; a separate file while a chat is open.
                    if ProcessInfo.processInfo.arguments.contains("--layout-report") {
                        for _ in 0..<30 {
                            try? await Task.sleep(nanoseconds: 10_000_000_000)
                            var report = ""
                            for account in model.accounts { report += "== \(account.name)\n" + (await model.page(for: account).layoutReport()) + "\n" }
                            let file = model.openChats.isEmpty ? "layout-report.txt" : "layout-report-chat.txt"
                            try? report.write(to: URL.documentsDirectory.appending(path: file), atomically: true, encoding: .utf8)
                        }
                    }
                }
                // Cover the chats before iPhone takes the app switcher's picture.
                .onChange(of: phase) { _, now in if now == .active { model.cameBack() } else { model.leaving(background: now == .background) } }
        }
    }
}
