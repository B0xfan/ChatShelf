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
                }
                // Cover the chats before iPhone takes the app switcher's picture.
                .onChange(of: phase) { _, now in if now == .active { model.cameBack() } else { model.leaving(background: now == .background) } }
        }
    }
}
