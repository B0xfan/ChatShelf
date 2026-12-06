import Foundation

/// Everything an agent can do in Chat Shelf. The CLI, `help` and the MCP tools all read this list.
/// There is deliberately no command that sends a message: John presses send himself.
enum AgentCommands {
    static let accountParam = AgentCommand.Param(name: "account", help: "the account's name or id (not needed with only one account)")

    static let all: [AgentCommand] = [
        AgentCommand(name: "status", summary: "List the WhatsApp accounts in Chat Shelf with their unread counts.",
                     example: "chatshelf status --json", readOnly: true) { _, model in
            ["accounts": model.accounts.map { account in
                ["id": short(account.id), "name": account.name, "kind": account.kind.label.lowercased(),
                 "unread": model.unreadCount(account.id), "shown": model.state.book.selectedID == account.id] as JSONObject
            }]
        },
        AgentCommand(name: "chats list", summary: "List the chats at the top of an account's chat list, newest first, with unread counts and the last message.",
                     params: [accountParam, .init(name: "limit", kind: .integer, help: "at most this many chats (default 30)")],
                     example: "chatshelf chats list --account \"Surf Shop\" --json", readOnly: true) { args, model in
            var result = try await ChatReader.run("list", on: page(args, model).webView, limit: args.int("limit", default: 30))
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "chats read", summary: "Open a chat and return its latest text messages. This shows that chat in its account and marks it read, as when John clicks it.",
                     params: [accountParam, .init(name: "chat", required: true, help: "the chat's name as `chats list` shows it"),
                              .init(name: "limit", kind: .integer, help: "at most this many of the latest messages (default 30)")],
                     example: "chatshelf chats read --account \"Surf Shop\" --chat \"Ana\" --json") { args, model in
            var result = try await ChatReader.run("read", on: page(args, model).webView, chat: args.required("chat"),
                                                  limit: args.int("limit", default: 30))
            result["ok"] = nil
            return result
        },
        AgentCommand(name: "reply draft", summary: "Open a chat and type a reply into its message box for John to check and send. It is never sent. Fails if the box already has text.",
                     params: [accountParam, .init(name: "chat", required: true, help: "the chat's name as `chats list` shows it"),
                              .init(name: "text", required: true, help: "the reply. Line breaks become spaces")],
                     example: "chatshelf reply draft --account \"Surf Shop\" --chat \"Ana\" --text \"Yes, the board is ready.\" --json") { args, model in
            // shortcut: line breaks become spaces, because a typed line break can count as Enter (send) in WhatsApp. Upgrade if real multi-line drafts are needed.
            let text = try args.required("text").components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { throw AgentError.usage("--text is empty") }
            var result = try await ChatReader.run("draft", on: page(args, model).webView, chat: args.required("chat"), text: text)
            result["ok"] = nil
            return result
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
                     example: "chatshelf settings set --quiet off --json") { args, model in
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
                     example: "chatshelf notifications test --json") { args, model in
            let account = try account(args, model)
            let before = model.heldBack
            let notice = WebNotification(body: ["title": "Chat Shelf test", "body": "Notifications from \(account.name) work."])!
            model.received(notice, from: account.id)
            let permission = await model.notifier.permission()
            return ["shown": model.heldBack == before && permission == "allowed", "heldBack": model.heldBack != before,
                    "macPermission": permission] as JSONObject
        },
        AgentCommand(name: "account show", summary: "Show an account in the Chat Shelf window, as when John clicks it in the sidebar.",
                     params: [accountParam], example: "chatshelf account show --account \"Surf Shop\" --json") { args, model in
            let account = try account(args, model)
            model.select(account.id)
            return ["shown": account.name]
        },
        AgentCommand(name: "account reload", summary: "Reload an account's WhatsApp page. Use when it is stuck. It stays signed in.",
                     params: [accountParam], example: "chatshelf account reload --account \"Surf Shop\" --json") { args, model in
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
