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
    ]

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
