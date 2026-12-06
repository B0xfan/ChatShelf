import AppKit
import SwiftUI

/// Chat Shelf › Settings… (⌘,): a standard Mac settings window with a tab per topic in its toolbar.
/// AppKit's tab controller stands in for SwiftUI's Settings scene, because the app has no SwiftUI App.
enum SettingsTab: String, CaseIterable {
    case general, notifications, agents

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .notifications: return "bell"
        case .agents: return "sparkles"
        }
    }
}

@MainActor
enum SettingsWindow {
    static func make(model: ShelfModel) -> ShelfWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let host = NSHostingController(rootView: SettingsPane(tab: tab, model: model))
            host.sizingOptions = .preferredContentSize
            host.title = tab.title // the window title follows the chosen tab
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            tabs.addTabViewItem(item)
        }
        let window = ShelfWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct SettingsPane: View {
    let tab: SettingsTab
    @ObservedObject var model: ShelfModel
    /// Read from the Mac whenever the pane shows or the app comes forward (it can change in System Settings).
    @State private var opensAtLogin = false

    var body: some View {
        Form {
            switch tab {
            case .general: general
            case .notifications: notifications
            case .agents: agents
            }
        }
        .formStyle(.columns)
        .padding(.horizontal, 32)
        .padding(.vertical, 20)
        .frame(width: 600)
        .tint(Theme.personal)
    }

    @ViewBuilder private var general: some View {
        LabeledContent("Start:") {
            check("Open at login", Binding(get: { opensAtLogin }, set: { model.setOpensAtLogin($0); opensAtLogin = model.opensAtLogin }),
                  help: "Starts hidden. Notifications and the Dock count work without the window.")
        }
        .onAppear { opensAtLogin = model.opensAtLogin }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensAtLogin = model.opensAtLogin
        }
        LabeledContent("Menu bar:") {
            check("Show Chat Shelf in the menu bar", Binding(get: { model.state.menuBarIcon }, set: model.setMenuBarIcon),
                  help: "An icon with the unread count, and a list of your accounts.")
        }
        LabeledContent("Bring forward from anywhere:") {
            VStack(alignment: .leading, spacing: 4) {
                ShortcutRecorder(model: model)
                if model.shortcutTaken {
                    Text("Another app already uses this shortcut. Try a different one.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warningText)
                }
                helpText("Press it in any app and Chat Shelf comes to the front. Press it again to hide it. Off until you set one.")
            }
        }
        .padding(.bottom, 4)
        Picker("Appearance:", selection: Binding(get: { model.state.appearance }, set: model.setAppearance)) {
            ForEach(AppearanceChoice.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.radioGroup)
        .horizontalRadioGroupLayout()
    }

    @ViewBuilder private var notifications: some View {
        LabeledContent("Notifications:") {
            check("Show notifications for new messages", Binding(get: { model.state.notificationsOn }, set: model.setNotifications))
        }
        LabeledContent("Sound:") {
            check("Play a sound", Binding(get: { model.state.soundOn }, set: model.setSound))
                .disabled(!model.state.notificationsOn)
        }
        LabeledContent("Quiet:") {
            check("Hold back all notifications", Binding(get: { model.state.quiet }, set: model.setQuiet),
                  help: "Same as the Quiet button in the title bar (⇧⌘D).")
        }
    }

    @ViewBuilder private var agents: some View {
        LabeledContent("Agent access:") {
            check("Let agents read chats and type replies", Binding(get: { model.state.agentAccess }, set: model.setAgentAccess),
                  help: "Agents never press Send. You always do. Turn this off and every agent is refused until you turn it back on.")
        }
        LabeledContent("Activity:") {
            Button("Show Agent Activity") { NSApp.sendAction(#selector(AppDelegate.showAgentActivity), to: nil, from: nil) }
        }
    }

    /// A checkbox with its help text lined up under the checkbox's title.
    private func check(_ title: String, _ isOn: Binding<Bool>, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(title, isOn: isOn).toggleStyle(.checkbox)
            if let help { helpText(help).padding(.leading, 20) }
        }
        .padding(.bottom, help == nil ? 0 : 4)
    }

    private func helpText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300, alignment: .leading)
    }
}

/// Click, then press the key combination. Escape cancels. It needs ⌘, ⌥ or ⌃, so a plain letter
/// never becomes a shortcut that takes over typing in every app.
struct ShortcutRecorder: View {
    @ObservedObject var model: ShelfModel
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button { recording ? stop() : start() } label: {
                Text(recording ? "Type the shortcut" : model.state.shortcut?.display ?? "Record Shortcut")
                    .frame(minWidth: 110)
            }
            .help(recording ? "Press the keys now, or Escape to cancel" : "Click, then press the keys you want")
            Button("Clear") { model.setShortcut(nil) }
                .disabled(model.state.shortcut == nil)
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil } // Escape
            guard let shortcut = Self.shortcut(from: event) else { NSSound.beep(); return nil }
            model.setShortcut(shortcut)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func shortcut(from event: NSEvent) -> KeyShortcut? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !modifiers.isDisjoint(with: [.command, .option, .control]) else { return nil }
        guard let key = specialKeys[event.keyCode] ?? event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespaces),
              !key.isEmpty else { return nil }
        return KeyShortcut(keyCode: event.keyCode, modifiers: modifiers.rawValue, key: key)
    }

    /// Keys whose typed character is invisible or a private code.
    private static let specialKeys: [UInt16: String] = [
        49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}
