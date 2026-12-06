import Foundation

/// One line in Window › Agent Activity: what an agent did, when, and in which account.
struct ActivityEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var time: Date
    var agent: String
    var what: String
    var account: String
}

/// Agent Activity keeps the last 7 days, at most the newest 1,000 entries, newest first.
enum ActivityLog {
    static let keep: TimeInterval = 7 * 24 * 3600
    static let most = 1000

    static func adding(_ entry: ActivityEntry, to entries: [ActivityEntry], now: Date = Date()) -> [ActivityEntry] {
        pruned([entry] + entries, now: now)
    }

    static func pruned(_ entries: [ActivityEntry], now: Date = Date()) -> [ActivityEntry] {
        Array(entries.filter { now.timeIntervalSince($0.time) <= keep }.sorted { $0.time > $1.time }.prefix(most))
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
