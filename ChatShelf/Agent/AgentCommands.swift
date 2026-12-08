import Foundation

/// Everything an agent can do in Chat Shelf. The CLI, `help` and the MCP tools all read this list.
/// There is deliberately no command that sends a message: drafts wait on the Drafts page and John presses Send himself.
enum AgentCommands {
    static let accountParam = AgentCommand.Param(name: "account", help: "the account's name or id (not needed with only one account)")
    static let chatParam = AgentCommand.Param(name: "chat", required: true, help: "the chat's name as `chats list` shows it, or a phone number with its + country code, such as \"+506 8734 9268\". A number with no chat in the list loads the account's WhatsApp page again to open it")

    static let all: [AgentCommand] = [
        AgentCommand(name: "status", summary: "List the WhatsApp accounts in Chat Shelf with their unread counts.",
                     example: "chatshelf status --json", readOnly: true) { _, model in
            ["accounts": model.accounts.map { account in
                ["id": short(account.id), "name": account.name, "kind": account.kind.label.lowercased(),
                 "unread": model.unreadCount(account.id), "shown": model.state.book.selectedID == account.id] as JSONObject
            }]
        },
        AgentCommand(name: "chats list", summary: "List the chats at the top of an account's chat list, newest first, with unread counts, the last message (preview) and its time (lastTime, as WhatsApp shows it, such as 14:52 or Yesterday), lastFromMe: true when that last message is John's own (it shows a sent tick), such as his reply or his business's away message, number when the chat's name is a phone number (from the name only, so not proof of who it is: chats read gives the number from WhatsApp's own address), and isGroup (best effort: WhatsApp's default group picture). Playa Pages sign-in links show as [sign-in link hidden].",
                     params: [accountParam, .init(name: "limit", kind: .integer, help: "at most this many chats (default 30)")],
                     example: "chatshelf chats list --account \"Surf Shop\" --json", readOnly: true,
                     log: { _, _ in ActivityLog.listed }) { args, model in
            var result = try await ChatReader.run("list", on: page(args, model).webView, limit: args.int("limit", default: 30))
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "chats read", summary: "Open a chat and return its latest messages, oldest first, each with fromMe (true for John's own, his away and greeting messages too), sender, time and text, plus the chat's WhatsApp address from WhatsApp's own message ids (jid, such as 50687349268@c.us; null with no messages), number (+50687349268, only from an @c.us address, never from the chat's name; null for a group or a hidden @lid id) and isGroup (from the address; null when unknown), and any text waiting in its message box (draft). A photo, voice note, sticker, video or document shows as a placeholder such as [photo] or [voice note 0:19] (with media set): open the chat to see it. Playa Pages sign-in links show as [sign-in link hidden]. This shows that chat in its account and marks it read, as when John clicks it. Refuses (busy) while John has text in a WhatsApp box or is typing, instead of switching chats under him; it fails (invalid) if it can't tell John's messages from theirs.",
                     params: [accountParam, chatParam,
                              .init(name: "limit", kind: .integer, help: "at most this many of the latest messages (default 30)")],
                     example: "chatshelf chats read --account \"Surf Shop\" --chat \"Ana\" --json",
                     log: { _, result in "Read the chat with \(result["chat"] ?? "")" }) { args, model in
            var result = try await ChatReader.inChat("read", on: page(args, model), chat: args.required("chat"),
                                                  limit: args.int("limit", default: 30))
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "reply draft", summary: "Put a reply on Chat Shelf's Drafts page for John to check and send. Nothing is typed into WhatsApp and nothing is sent: John reads it there and presses Send himself. Opens the chat first (or starts one with a phone number) to note their messages since John's last reply and the chat's number, so Chat Shelf can warn John if they write again and Send refuses a chat with another number. A newer draft for the same chat replaces the older one. Refuses (usage) a reply not in English without --english, and their messages since John's last reply not in English without --their-english. Fails if the number is not on WhatsApp.",
                     params: [accountParam, chatParam,
                              .init(name: "text", required: true, help: "the reply, as it will be sent. Line breaks stay line breaks"),
                              .init(name: "english", help: "the reply in English, when it is in another language, so John knows what it says"),
                              .init(name: "their-text", help: "ignored, kept so older callers still work: the Drafts page always shows their newest message as read from the chat"),
                              .init(name: "their-english", repeatable: true, help: "their messages since John's last reply in English, when they are in another language: give it once per message, oldest first (or once per message not in English), or once for all of them together. Over MCP, a JSON list of strings does the same"),
                              .init(name: "note", help: "something John must do before sending, shown on the draft, such as \"Claim code DY3VDA. Approve it in the admin page first, then send this.\""),
                              .init(name: "note-link", help: "a Playa Pages page (https://playapages.com/...) the note's button opens, such as the admin page. Other links are dropped"),
                              .init(name: "business", help: "the business this chat is with, such as \"Allure Nails\", shown on the draft"),
                              .init(name: "listing", help: "its Playa Pages listing id, such as allure-nails"),
                              .init(name: "did", help: "what you already did for this chat, such as \"Added the listing Melanie, Bilingual Babysitting\""),
                              .init(name: "unsure", help: "why you are not sure about this reply, such as \"She sent a flyer I can't read\"")],
                     example: "chatshelf reply draft --account \"Surf Shop\" --chat \"Ana\" --text \"¡Sí, la tabla está lista!\" --english \"Yes, the board is ready!\" --json",
                     log: { _, result in "Drafted a reply to \(result["chat"] ?? "") · waiting in Drafts" }) { args, model in
            try await model.draftReply(args, in: account(args, model))
        },
        AgentCommand(name: "chats inspect", summary: "For fixing Chat Shelf when WhatsApp changes its page: the structure of the top chat-list rows and the open chat's last messages (attribute names, WhatsApp's ids and icons, digits shown as 9). No message text. Opens nothing.",
                     params: [accountParam], example: "chatshelf chats inspect --account \"Surf Shop\" --json", readOnly: true) { args, model in
            var result = try await ChatReader.run("inspect", on: page(args, model).webView)
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "chats snapshot", summary: "For checking the iPhone layout in the cloud against WhatsApp's real page: a copy of the account's WhatsApp page as laid out now (html), with WhatsApp's styles and every name, message, number and photo made up or grey, and no scripts. Archived is opened for the copy and closed again (archived: open, none, did not open, left open); chatOpen says whether a chat was open. Refused (invalid) if anything read from the page is still in the copy, and (busy) while John has text in a WhatsApp box. Command line only.",
                     params: [accountParam], example: "chatshelf chats snapshot --account \"Surf Shop\" --json", mcp: false,
                     log: { _, _ in "Saved a made-up copy of WhatsApp's page" }) { args, model in
            var result = try await PageSnapshot.take(on: page(args, model).webView)
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "drafts discard", summary: "Take a draft off the Drafts page, such as one of yours that no longer fits. It sends nothing. A draft John changed or is editing stays.",
                     params: [accountParam, .init(name: "chat", required: true, help: "the chat's name as `reply draft` answered it")],
                     example: "chatshelf drafts discard --account \"Surf Shop\" --chat \"Ana\" --json",
                     log: { _, result in "Discarded the draft for \(result["discarded"] ?? "")" }) { args, model in
            let account = try account(args, model), chat = try args.required("chat")
            guard let draft = model.drafts.first(where: { $0.account == account.id && $0.chat == chat }) else {
                throw AgentError.notFound("no draft for \"\(chat)\" in \(account.name)")
            }
            guard !draft.editedByJohn, draft.id != model.editingDraft else {
                throw AgentError(code: "busy", message: "John has changed the draft for \(chat) himself. It stays; tell John.", exit: 1)
            }
            model.discardDraft(draft.id)
            return ["discarded": chat]
        },
        AgentCommand(name: "wait", summary: "Wait until a new WhatsApp message comes in, in any account or only the one given, and say which account and chat. Quiet and the notification settings don't affect it. When the time runs out it answers arrived: false. After it answers, run chats list to catch anything else unread.",
                     params: [.init(name: "account", help: "only this account's messages (default: any account)"),
                              .init(name: "timeout", kind: .integer, help: "give up after this many seconds (default 300, at most 3600)")],
                     example: "chatshelf wait --timeout 300 --json", readOnly: true, queued: false) { args, model in
            let only = try args.string("account").map { _ in try account(args, model) }
            let seconds = try args.int("timeout", default: 300)
            guard seconds <= 3600 else { throw AgentError.usage("--timeout must be 3600 seconds or less") }
            let message = await model.waitForMessage(in: only?.id, seconds: Double(seconds))
            guard model.state.agentAccess else { throw AgentError.accessOff } // turned off during the wait
            guard let message else { return ["arrived": false] }
            return ["arrived": true, "account": model.state.book.account(message.account)?.name ?? "", "chat": message.chat,
                    "unread": model.unreadCount(message.account)] as JSONObject
        },
        AgentCommand(name: "settings show", summary: "Show Chat Shelf's settings: Quiet, notifications, sound, appearance, whether macOS allows its notifications, and how many were held back since launch.",
                     example: "chatshelf settings show --json", readOnly: true) { _, model in
            await settings(model)
        },
        AgentCommand(name: "settings set", summary: "Change Chat Shelf's settings. Give only the ones to change.",
                     params: [.init(name: "quiet", kind: .boolean, help: "on holds back every notification"),
                              .init(name: "notifications", kind: .boolean, help: "off stops all notifications"),
                              .init(name: "sound", kind: .boolean, help: "off makes notifications silent"),
                              .init(name: "appearance", help: "automatic, light or dark")],
                     example: "chatshelf settings set --quiet off --json", log: { args, _ in
            var done: [String] = []
            for (flag, name) in [("quiet", "Quiet"), ("notifications", "notifications"), ("sound", "sound")] {
                if let on = try? args.bool(flag) { done.append("Turned \(name) \(on ? "on" : "off")") }
            }
            if let raw = args.string("appearance") { done.append("Set appearance to \(AppearanceChoice(rawValue: raw.lowercased())?.label ?? raw)") }
            return done.joined(separator: ", ")
        }) { args, model in
            let appearance = try args.string("appearance").map { raw in
                guard let choice = AppearanceChoice(rawValue: raw.lowercased()) else {
                    throw AgentError.usage("--appearance must be automatic, light or dark, not \"\(raw)\"")
                }
                return choice
            }
            let quiet = try args.bool("quiet"), notifications = try args.bool("notifications"), sound = try args.bool("sound")
            guard quiet != nil || notifications != nil || sound != nil || appearance != nil else {
                throw AgentError.usage("give at least one of --quiet, --notifications, --sound, --appearance")
            }
            if let quiet { model.setQuiet(quiet) }
            if let notifications { model.setNotifications(notifications) }
            if let sound { model.setSound(sound) }
            if let appearance { model.setAppearance(appearance) }
            return await settings(model)
        },
        AgentCommand(name: "notifications test", summary: "Show a test notification on the Mac, the same way a WhatsApp message would. The first time, macOS asks John to allow Chat Shelf's notifications. Quiet and the notifications switch hold it back like any other.",
                     params: [accountParam],
                     example: "chatshelf notifications test --json", log: { _, _ in "Showed a test notification" }) { args, model in
            let account = try account(args, model)
            let before = model.heldBack
            let notice = WebNotification(body: ["title": "Chat Shelf test", "body": "Notifications from \(account.name) work."])!
            model.received(notice, from: account.id, kind: .notice) // not a real message: no Reply, wakes no waiting agent
            let permission = await model.notifier.permission()
            return ["shown": model.heldBack == before && permission == "allowed", "heldBack": model.heldBack != before,
                    "macPermission": permission] as JSONObject
        },
        AgentCommand(name: "account show", summary: "Show an account in the Chat Shelf window, as when John clicks it in the sidebar.",
                     params: [accountParam], example: "chatshelf account show --account \"Surf Shop\" --json",
                     log: { _, _ in "Showed the account" }) { args, model in
            let account = try account(args, model)
            model.select(account.id)
            return ["shown": account.name]
        },
        // Write-once: a key in place is never replaced or read back here, so an agent can't swap in its own and sign links.
        // Only John replaces it: Settings › Agents › Forget Link Key, then this again.
        AgentCommand(name: "links key set", summary: "Set the key chatshelf:// links from Playa Pages' admin page are signed with (the same as the Worker's CHATSHELF_LINK_KEY secret), once: it refuses while a key is set. Only John can clear it, in Settings. Links without a good signature are ignored. Give --key - to pass it on standard input. The key is never shown back. Command line only, not over MCP.",
                     params: [.init(name: "key", required: true, secret: true, help: "the key: 64 or more hex characters. - reads it from standard input")],
                     example: "printf %s \"$KEY\" | chatshelf links key set --key - --json", mcp: false,
                     log: { _, _ in "Set the key for chatshelf:// links" }) { args, model in
            guard model.file.loadLinkKey()?.isEmpty != false else {
                model.logActivity(agent: args.agent, what: "Refused to replace the key for chatshelf:// links", account: "All accounts")
                throw AgentError(code: "refused", message: "a link key is already set. Only John can clear it, in Chat Shelf's Settings › Agents. Nothing was changed.", exit: 1)
            }
            let key = try args.required("key")
            guard key.count >= 64, key.allSatisfy(\.isHexDigit) else { throw AgentError.usage("--key must be 64 or more hex characters") }
            try model.file.saveLinkKey(key)
            return ["set": true]
        },
        AgentCommand(name: "account reload", summary: "Reload an account's WhatsApp page. Use when it is stuck. It stays signed in.",
                     params: [accountParam], example: "chatshelf account reload --account \"Surf Shop\" --json",
                     log: { _, _ in "Reloaded the account" }) { args, model in
            let account = try account(args, model)
            model.pages[account.id]?.reload()
            return ["reloaded": account.name]
        },
    ]

    @MainActor
    static func settings(_ model: ShelfModel) async -> JSONObject {
        let state = model.state
        return ["quiet": state.quiet, "notifications": state.notificationsOn, "sound": state.soundOn,
                "appearance": state.appearance.rawValue, "macPermission": await model.notifier.permission(),
                "heldBackSinceLaunch": model.heldBack]
    }

    /// How long the CLI waits for an answer: `wait` gets its own timeout plus a margin.
    static func answerWithin(_ command: String, _ values: [String: String]) -> Int {
        // A chat opened by phone number loads WhatsApp again first, which can take up to 45 s.
        command == "wait" ? (Int(values["timeout"] ?? "") ?? 300) + 30 : ["chats read", "reply draft"].contains(command) ? 120 : 60
    }

    static func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }

    /// The account named by --account: its name (any case), or any unique start of its id.
    @MainActor
    static func account(_ args: Args, _ model: ShelfModel) throws -> Account {
        let accounts = model.accounts
        guard let wanted = args.string("account"), !wanted.isEmpty else {
            if accounts.count == 1 { return accounts[0] }
            throw AgentError.usage(accounts.isEmpty ? "Chat Shelf has no accounts yet"
                                   : "more than one account. Add --account with one of: \(accounts.map(\.name).joined(separator: ", "))")
        }
        if let byName = accounts.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) { return byName }
        let byID = accounts.filter { $0.id.uuidString.lowercased().hasPrefix(wanted.lowercased()) }
        if byID.count == 1 { return byID[0] }
        throw AgentError.notFound("no account \"\(wanted)\". Run `chatshelf status`")
    }

    @MainActor
    static func page(_ args: Args, _ model: ShelfModel) throws -> AccountPage {
        model.page(for: try account(args, model))
    }
}
