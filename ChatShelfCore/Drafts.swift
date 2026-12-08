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
    /// Their messages since John's last reply, oldest first (photos and voice notes as "[photo]", "[voice note 0:19]"),
    /// each with the helper's English when it gave one per message.
    var theirMessages: [TheirMessage] = []
    /// The helper's English for all of those messages together, when it gave one line for them.
    var theirEnglish: String?
    /// WhatsApp's time of John's last message in the chat when the draft was made, such as "14:12".
    var lastReplyTime: String?
    /// Links John already sent in the chat (as `DraftQueue.linkKey` writes them) and when, to mark a link in the reply as already sent.
    var johnLinks: [String: String] = [:]
    /// Something John must do first, with an optional web page for it.
    var note: String?
    var noteLink: URL?
    var agent: String
    /// Their newest message when the draft was made (WhatsApp's time and text), to spot a newer one at Send.
    var lastIn: String?
    /// The chat's last-message line in WhatsApp's chat list when the draft was made, to spot a newer message without opening the chat.
    var preview: String?
    /// The chat's WhatsApp number ("+50687349268"), read by Chat Shelf, never given by an agent. Send refuses a chat with another number.
    var number: String?
    /// From the helper, for the card: the business, its Playa Pages listing id, what the helper already did, why it is unsure.
    var business: String?
    var listing: String?
    var did: String?
    var unsure: String?
    /// They wrote again after the draft was made.
    var stale = false
    /// John changed the reply himself: an agent can't replace it.
    var editedByJohn = false
}

extension Draft {
    /// Reads drafts saved by an older Chat Shelf too: fields it didn't have start empty, so no waiting draft is lost.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        time = try c.decode(Date.self, forKey: .time)
        account = try c.decode(UUID.self, forKey: .account)
        chat = try c.decode(String.self, forKey: .chat)
        text = try c.decode(String.self, forKey: .text)
        english = try c.decodeIfPresent(String.self, forKey: .english)
        theirMessages = try c.decodeIfPresent([TheirMessage].self, forKey: .theirMessages) ?? []
        theirEnglish = try c.decodeIfPresent(String.self, forKey: .theirEnglish)
        lastReplyTime = try c.decodeIfPresent(String.self, forKey: .lastReplyTime)
        johnLinks = try c.decodeIfPresent([String: String].self, forKey: .johnLinks) ?? [:]
        note = try c.decodeIfPresent(String.self, forKey: .note)
        noteLink = try c.decodeIfPresent(URL.self, forKey: .noteLink)
        agent = try c.decode(String.self, forKey: .agent)
        lastIn = try c.decodeIfPresent(String.self, forKey: .lastIn)
        preview = try c.decodeIfPresent(String.self, forKey: .preview)
        number = try c.decodeIfPresent(String.self, forKey: .number)
        business = try c.decodeIfPresent(String.self, forKey: .business)
        listing = try c.decodeIfPresent(String.self, forKey: .listing)
        did = try c.decodeIfPresent(String.self, forKey: .did)
        unsure = try c.decodeIfPresent(String.self, forKey: .unsure)
        stale = try c.decodeIfPresent(Bool.self, forKey: .stale) ?? false
        editedByJohn = try c.decodeIfPresent(Bool.self, forKey: .editedByJohn) ?? false
    }
}

/// One of their messages on a draft.
struct TheirMessage: Codable, Equatable {
    var text: String
    /// WhatsApp's time, such as "15:05".
    var time: String?
    var english: String?
    /// A photo, voice note and so on ("photo", "voice note 0:19"); `text` then starts with it in brackets.
    var media: String?
}

/// A link in a reply, and when John already sent it in the chat (nil: new).
struct ReplyLink: Hashable {
    var shown: String
    var sentAt: String?
}

/// Why a draft can't be made, in words an agent can act on.
struct DraftProblem: Error, Equatable {
    var message: String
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
        return row["lastFromMe"] as? Bool != true && (row["preview"] as? String ?? "") != before
    }

    /// Where John last replied in the chat. A run of his messages starting within a minute of theirs is taken as his
    /// business's automatic away or greeting message, not a reply, so the question it answered still counts as waiting.
    /// shortcut: WhatsApp Web doesn't mark automatic messages; a reply John typed within a minute reads as automatic too,
    /// which only shows an already answered message again.
    static func lastReply(_ messages: [[String: Any]]) -> Int? {
        var end = messages.count
        while let last = messages[..<end].lastIndex(where: { $0["fromMe"] as? Bool == true }) {
            var start = last
            while start > 0, messages[start - 1]["fromMe"] as? Bool == true { start -= 1 }
            // Automatic only when the whole run came within a minute of theirs, on the same day.
            guard start > 0, let theirs = minute(messages[start - 1]["time"]), let first = minute(messages[start]["time"]),
                  let latest = minute(messages[last]["time"]), (0...1).contains(first - theirs), (0...1).contains(latest - theirs),
                  sameDay(messages[start - 1]["time"], messages[last]["time"]) else { return last }
            end = start - 1
        }
        return nil
    }

    /// "15:05, 12/7/2026" or "3:05 p.m." as minutes after midnight.
    static func minute(_ time: Any?) -> Int? {
        guard let text = time as? String, let match = text.range(of: #"^\d{1,2}:\d{2}"#, options: .regularExpression) else { return nil }
        let parts = text[match].split(separator: ":").compactMap { Int($0) }
        let half = text.range(of: #"^\d{1,2}:\d{2}\s?[ap]\.?\s?m"#, options: [.regularExpression, .caseInsensitive]).map { text[$0].lowercased() }
        let hour = half.map { parts[0] % 12 + ($0.contains("p") ? 12 : 0) } ?? parts[0]
        return hour * 60 + parts[1]
    }

    /// Same date, as far as the times say: a photo's or voice note's time has no date, which can't tell otherwise.
    static func sameDay(_ a: Any?, _ b: Any?) -> Bool {
        let day = { (time: Any?) in (time as? String)?.split(separator: ",", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } }
        guard let first = day(a), let second = day(b) else { return true }
        return first == second
    }

    /// What they wrote since John last replied, as `chats read` gives it (his own messages after that left out).
    static func sinceMyLast(_ messages: [[String: Any]]) -> [[String: Any]] {
        let start = lastReply(messages).map { $0 + 1 } ?? 0
        return messages[start...].filter { $0["fromMe"] as? Bool != true }
    }

    /// Their messages since John's last reply with the helper's English (`--their-english`: one line, or a JSON list,
    /// which the CLI makes from the flag given more than once). A list goes one per message, or one per message not in
    /// English, in order; a single line covers them all. Refuses when a message is clearly not English and has none.
    static func theirMessages(_ messages: [[String: Any]], english raw: String?) throws -> (messages: [TheirMessage], english: String?) {
        var theirs = sinceMyLast(messages).map {
            TheirMessage(text: $0["text"] as? String ?? "", time: shortTime($0["time"] as? String), media: $0["media"] as? String)
        }
        let given = englishList(raw)
        let foreign = theirs.indices.filter { AgentText.clearlyNotEnglish(theirs[$0].text) }
        if given.isEmpty {
            guard foreign.isEmpty else {
                let list = foreign.map { "\"\(theirs[$0].text)\"" }.joined(separator: ", ")
                throw DraftProblem(message: "their messages since John's last reply are not in English: \(list). Give --their-english "
                                   + "once per message, in order (or one --their-english for all of them together).")
            }
            return (theirs, nil)
        }
        if given.count == 1 && theirs.count != 1 && foreign.count != 1 { return (theirs, given[0]) }
        let targets = given.count == theirs.count ? Array(theirs.indices) : given.count == foreign.count ? foreign : nil
        guard let targets else {
            throw DraftProblem(message: "--their-english was given \(given.count) times, but there are \(theirs.count) messages from them "
                               + "since John's last reply, \(foreign.count) of them not in English. Give one per message, or one for all of them.")
        }
        for (index, english) in zip(targets, given) where !english.isEmpty { theirs[index].english = english }
        if let missing = foreign.first(where: { theirs[$0].english == nil }) {
            throw DraftProblem(message: "--their-english is empty for \"\(theirs[missing].text)\", which is not in English.")
        }
        return (theirs, nil)
    }

    /// John's last message in the chat: its time, and the links he sent in the chat with when (the latest time for each).
    static func johnsSide(_ messages: [[String: Any]]) -> (lastReply: String?, links: [String: String]) {
        var links: [String: String] = [:]
        for message in messages where message["fromMe"] as? Bool == true {
            for key in linkKeys(message["text"] as? String ?? "") { links[key] = shortTime(message["time"] as? String) ?? "" }
        }
        return (lastReply(messages).flatMap { shortTime(messages[$0]["time"] as? String) }, links)
    }

    private static let linkFinder = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The links in a text, each as host and path ("playapages.com/l/allure-nails"): no scheme, www, query or trailing slash,
    /// so the same page matches however it was written.
    static func linkKeys(_ text: String) -> [String] {
        linkFinder.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  var host = url.host?.lowercased() else { return nil }
            if host.hasPrefix("www.") { host.removeFirst(4) }
            let path = url.path.hasSuffix("/") ? String(url.path.dropLast()) : url.path
            return host + path
        }
    }

    /// The reply's links for the card: Playa Pages' own as just their path ("/l/allure-nails"), with when John already sent each.
    static func replyLinks(_ draft: Draft) -> [ReplyLink] {
        var seen = Set<String>()
        return linkKeys(draft.text).filter { seen.insert($0).inserted }.map { key in
            ReplyLink(shown: key.hasPrefix("playapages.com/") ? String(key.dropFirst("playapages.com".count)) : key, sentAt: draft.johnLinks[key])
        }
    }

    /// The name is just that phone number, written any way ("+506 8734 9268").
    static func isNumber(_ name: String, _ number: String?) -> Bool {
        guard let number, name.range(of: #"^\+[\d\s().-]+$"#, options: .regularExpression) != nil else { return false }
        return name.filter(\.isNumber) == number.filter(\.isNumber)
    }

    /// A Playa Pages listing id the card can link to (letters, digits and dashes only), as https://playapages.com/l/<id>.
    static func listingLink(_ listing: String?) -> URL? {
        guard let listing, listing.range(of: #"^[a-z0-9][a-z0-9-]{0,99}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://playapages.com/l/" + listing)
    }

    /// A helper's text for the card as one line: line breaks and control characters become spaces, clipped to `max`.
    static func helperLine(_ raw: String?, max: Int) -> String? {
        guard let raw else { return nil }
        let scalars = raw.unicodeScalars.map { scalar -> Unicode.Scalar in
            let kind = scalar.properties.generalCategory
            // Format characters can flip text direction; the emoji joiner stays.
            return [.control, .lineSeparator, .paragraphSeparator].contains(kind) || (kind == .format && scalar != "\u{200D}") ? " " : scalar
        }
        let flat = String(String.UnicodeScalarView(scalars)).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        guard !flat.isEmpty else { return nil }
        return flat.count > max ? String(flat.prefix(max - 1)) + "…" : flat
    }

    /// `--their-english` as a list: a JSON list of lines, or one line.
    static func englishList(_ raw: String?) -> [String] {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return [] }
        if raw.hasPrefix("["), let list = try? JSONDecoder().decode([String?].self, from: Data(raw.utf8)) {
            return list.map { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return [raw]
    }

    /// "+50687349268" as WhatsApp writes Costa Rican numbers, "+506 8734 9268"; other countries' as given.
    static func phone(_ number: String) -> String {
        let digits = number.filter(\.isNumber)
        guard digits.hasPrefix("506"), digits.count == 11 else { return "+" + digits }
        let local = digits.dropFirst(3)
        return "+506 \(local.prefix(4)) \(local.suffix(4))"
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
