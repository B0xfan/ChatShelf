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
                    // --layout-report: after the pages settle, writes their sizes (no chat text) to the app's Documents folder.
                    if ProcessInfo.processInfo.arguments.contains("--layout-report") {
                        try? await Task.sleep(nanoseconds: 25_000_000_000)
                        var report = ""
                        for account in model.state.book.accounts { report += "== \(account.name)\n" + (await model.page(for: account).layoutReport()) + "\n" }
                        try? report.write(to: URL.documentsDirectory.appending(path: "layout-report.txt"), atomically: true, encoding: .utf8)
                    }
                }
                // Cover the chats before iPhone takes the app switcher's picture.
                .onChange(of: phase) { _, now in if now == .active { model.cameBack() } else { model.leaving(background: now == .background) } }
        }
    }
}
