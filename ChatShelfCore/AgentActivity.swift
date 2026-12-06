import Foundation

/// One line in Window › Agent Activity: what an agent did, when, and in which account.
struct ActivityEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var time: Date
    var agent: String
    var what: String
    var account: String
}

/// Agent Activity keeps the last 7 days, newest first. Only "Listed chats" lines are capped, at the newest 1,000,
/// so an agent listing chats in a loop can't push the read and reply lines out.
enum ActivityLog {
    static let keep: TimeInterval = 7 * 24 * 3600
    static let most = 1000
    static let listed = "Listed chats"

    static func adding(_ entry: ActivityEntry, to entries: [ActivityEntry], now: Date = Date()) -> [ActivityEntry] {
        pruned([entry] + entries, now: now)
    }

    static func pruned(_ entries: [ActivityEntry], now: Date = Date()) -> [ActivityEntry] {
        var listedLeft = most
        return entries.filter { now.timeIntervalSince($0.time) <= keep }.sorted { $0.time > $1.time }.filter {
            guard $0.what == listed else { return true }
            listedLeft -= 1
            return listedLeft >= 0
        }.prefix(10 * most).map { $0 } // backstop for an agent reading or replying in a loop
    }

    /// The name an agent goes by: what its MCP client or CHATSHELF_AGENT says, "Agent" when nothing does.
    static func agentName(_ raw: String?) -> String {
        let name = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Agent" }
        if name.lowercased().contains("claude") { return "Claude" } // MCP clients say "claude-code", "claude-ai"
        return String(name.prefix(1).uppercased() + name.dropFirst().prefix(39))
    }
}

extension ShelfFile {
    /// activity.json, next to the account list (so test runs keep theirs in the throwaway folder).
    var activityURL: URL { directory.appendingPathComponent("activity.json") }

    func loadActivity(now: Date = Date()) -> [ActivityEntry] {
        guard let data = try? Data(contentsOf: activityURL),
              let entries = try? JSONDecoder().decode([ActivityEntry].self, from: data) else { return [] }
        return ActivityLog.pruned(entries, now: now)
    }

    func saveActivity(_ entries: [ActivityEntry]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: activityURL, options: .atomic)
    }
}
