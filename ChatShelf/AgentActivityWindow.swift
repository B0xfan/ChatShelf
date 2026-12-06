import AppKit
import SwiftUI

/// Window › Agent Activity (⌥⌘A): everything an agent did in the last 7 days, newest first.
@MainActor
enum AgentActivityWindow {
    static func make(model: ShelfModel) -> ShelfWindow {
        let window = ShelfWindow(contentViewController: NSHostingController(rootView: AgentActivityView(model: model)))
        window.title = "Agent Activity"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 780, height: 360))
        window.setFrameAutosaveName("ChatShelfAgentActivity")
        window.center()
        return window
    }
}

struct AgentActivityView: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        Table(model.activity) {
            TableColumn("Time") { Text(Self.time($0.time)).monospacedDigit() }.width(80)
            TableColumn("Agent", value: \.agent).width(80)
            TableColumn("What it did", value: \.what).width(min: 200)
            TableColumn("Account", value: \.account).width(110)
        }
        .overlay {
            if model.activity.isEmpty {
                Text("Nothing in the last 7 days. What agents read and type shows here.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 520, minHeight: 240)
    }

    /// "10:42" today, "Dec 4, 10:42" before.
    static func time(_ date: Date) -> String {
        date.formatted(Calendar.current.isDateInToday(date) ? .dateTime.hour().minute()
                       : .dateTime.month(.abbreviated).day().hour().minute())
    }
}
