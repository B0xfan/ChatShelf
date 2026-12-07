import Foundation

/// A reply an agent drafted, waiting on the Drafts page until John sends, edits or discards it.
/// Agents can only add drafts; only John's Send click sends one.
struct Draft: Codable, Equatable, Identifiable {
    var id = UUID()
    var time: Date
    var account: UUID
    /// The chat's name as WhatsApp shows it.
    var chat: String
    var text: String
    /// The reply in English, when it is in another language.
    var english: String?
    /// The message the reply answers, and its English.
    var theirText: String?
    var theirEnglish: String?
    /// WhatsApp's time for that message, such as "15:05".
    var theirTime: String?
    /// Something John must do first, with an optional web page for it.
    var note: String?
    var noteLink: URL?
    var agent: String
    /// Their newest message when the draft was made (WhatsApp's time and text), to spot a newer one at Send.
    var lastIn: String?
    /// The chat's last-message line in WhatsApp's chat list when the draft was made, to spot a newer message without opening the chat.
    var preview: String?
    /// They wrote again after the draft was made.
    var stale = false
    /// John changed the reply himself: an agent can't replace it.
    var editedByJohn = false
}

enum DraftQueue {
    /// Newest first. A newer draft for the same chat replaces the older one, which no longer answers their latest message,
    /// unless John changed that one himself or is editing it (`editing`): then nil, and nothing changes.
    static func adding(_ draft: Draft, to drafts: [Draft], editing: UUID? = nil) -> (drafts: [Draft], replaced: Bool)? {
        let same = drafts.filter { $0.account == draft.account && $0.chat == draft.chat }
        if same.contains(where: { $0.editedByJohn || $0.id == editing }) { return nil }
        return ([draft] + drafts.filter { $0.account != draft.account || $0.chat != draft.chat }, !same.isEmpty)
    }

    /// A message as `chats read` gives it, reduced to what tells it apart: its time and text.
    static func key(_ message: [String: Any]?) -> String? {
        message.map { "\($0["time"] as? String ?? "")|\($0["text"] as? String ?? "")" }
    }

    /// WhatsApp's "15:05, 12/7/2026" as "15:05".
    static func shortTime(_ raw: String?) -> String? {
        raw?.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    /// From the chat list alone: the chat's last line changed since the draft and isn't John's own message.
    /// A chat no longer in the list says nothing.
    /// A draft made while the chat's row wasn't readable says nothing either.
    static func newerInList(_ draft: Draft, rows: [[String: Any]]) -> Bool {
        guard let before = draft.preview, let row = rows.first(where: { $0["name"] as? String == draft.chat }) else { return false }
        return row["mine"] as? Bool != true && (row["preview"] as? String ?? "") != before
    }

    /// The note's button only opens Playa Pages' own site over https; any other link is dropped.
    static func allowedLink(_ raw: String) -> URL? {
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.user == nil, url.port == nil,
              let host = url.host?.lowercased(), ["playapages.com", "www.playapages.com"].contains(host) else { return nil }
        return url
    }
}

extension ShelfFile {
    /// drafts.json, next to the account list (so test runs keep theirs in the throwaway folder).
    var draftsURL: URL { directory.appendingPathComponent("drafts.json") }

    func loadDrafts() -> [Draft] {
        guard let data = try? Data(contentsOf: draftsURL) else { return [] }
        do {
            return try JSONDecoder().decode([Draft].self, from: data)
        } catch {
            // Keep a damaged file for a look later instead of overwriting it: drafts are never silently lost.
            try? FileManager.default.moveItem(at: draftsURL, to: directory.appendingPathComponent("drafts.damaged-\(Int(Date().timeIntervalSince1970)).json"))
            return []
        }
    }

    func saveDrafts(_ drafts: [Draft]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(drafts).write(to: draftsURL, options: .atomic)
    }
}
