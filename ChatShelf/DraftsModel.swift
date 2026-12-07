import AppKit
import WebKit

/// The Drafts page's logic. Agents only add drafts (`reply draft`); sending happens only from John's Send click,
/// and there is no agent command that reaches `sendDraft`.
extension ShelfModel {
    /// Line breaks kept (typed later the way Shift+Enter does, never as Enter, which sends), ends trimmed.
    static func cleanReply(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setDrafts(_ new: [Draft]) {
        drafts = new
        do { try file.saveDrafts(drafts) } catch { NSLog("Chat Shelf: couldn't save the drafts: \(error.localizedDescription)") }
    }

    private func change(_ id: UUID, _ edit: (inout Draft) -> Void) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        var list = drafts
        edit(&list[index])
        setDrafts(list)
    }

    func showDrafts() {
        showingDrafts = true
        Task { await checkDrafts() }
    }

    // MARK: From agents

    /// `reply draft`: opens the chat to note their newest message, then puts the reply on the Drafts page.
    /// Nothing is typed into WhatsApp and nothing is sent.
    func draftReply(_ args: Args, in account: Account) async throws -> JSONObject {
        let text = Self.cleanReply(try args.required("text"))
        guard !text.isEmpty else { throw AgentError.usage("--text is empty") }
        let given = { (name: String) -> String? in
            let value = Self.cleanReply(args.string(name) ?? "")
            return value.isEmpty ? nil : value
        }
        let link = try given("note-link").map { raw -> URL in
            guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
                throw AgentError.usage("--note-link must be a web address starting with https://, not \"\(raw)\"")
            }
            return url
        }
        let page = self.page(for: account), asked = try args.required("chat")
        let read = try await ChatReader.inChat("read", on: page, chat: asked)
        let chat = read["chat"] as? String ?? asked
        let lastIn = (read["messages"] as? [JSONObject])?.last { $0["fromMe"] as? Bool == false }
        let rows = (try? await ChatReader.run("peek", on: page.webView))?["chats"] as? [JSONObject]
        let theirs = given("their-text") ?? lastIn?["text"] as? String
        let draft = Draft(time: Date(), account: account.id, chat: chat, text: text, english: given("english"),
                          theirText: theirs, theirEnglish: given("their-english"),
                          // Their time only when the message shown is the one the chat has.
                          theirTime: theirs == lastIn?["text"] as? String ? DraftQueue.shortTime(lastIn?["time"] as? String) : nil,
                          note: given("note"), noteLink: link, agent: args.agent, lastIn: DraftQueue.key(lastIn),
                          preview: rows?.first { $0["name"] as? String == chat }?["preview"] as? String)
        let added = DraftQueue.adding(draft, to: drafts)
        setDrafts(added.drafts)
        agentDrafted(args.agent, chat: chat, in: account.id)
        return ["chat": chat, "drafted": true, "sent": false, "waitingIn": "Drafts", "replacedOlderDraft": added.replaced]
    }

    // MARK: John's clicks

    func discardDraft(_ id: UUID) {
        draftProblems[id] = nil
        setDrafts(drafts.filter { $0.id != id })
    }

    /// An edited reply no longer matches its English, so the English goes.
    func editDraft(_ id: UUID, text raw: String) {
        let text = Self.cleanReply(raw)
        guard !text.isEmpty else { return }
        change(id) { draft in
            if draft.text != text { draft.english = nil }
            draft.text = text
        }
    }

    /// Marks drafts whose chat has a newer message, from each account's chat list. Opens nothing.
    func checkDrafts() async {
        for id in Set(drafts.map(\.account)) {
            guard let webView = pages[id]?.webView,
                  let rows = (try? await ChatReader.run("peek", on: webView))?["chats"] as? [JSONObject] else { continue }
            for draft in drafts where draft.account == id && !draft.stale && DraftQueue.newerInList(draft, rows: rows) {
                change(draft.id) { $0.stale = true }
            }
        }
    }

    enum SendOutcome: Sendable { case sent, stale, failed(String) }

    /// Send: checks for a newer message from them, opens the chat, types the reply and presses WhatsApp's send.
    /// A draft already marked stale is sent anyway (John has seen the warning: the button says Send Anyway).
    func sendDraft(_ id: UUID) async {
        guard let draft = drafts.first(where: { $0.id == id }), !draftsSending.contains(id) else { return }
        guard let account = state.book.account(draft.account) else { return draftProblems[id] = "That account is no longer in Chat Shelf." }
        draftsSending.insert(id)
        draftProblems[id] = nil
        let outcome = await AgentRouter.oneAtATime { await self.trySend(draft, in: account) }
        draftsSending.remove(id)
        switch outcome {
        case .sent: setDrafts(drafts.filter { $0.id != id })
        case .stale: change(id) { $0.stale = true }
        case .failed(let why): draftProblems[id] = why
        }
    }

    private func trySend(_ draft: Draft, in account: Account) async -> SendOutcome {
        let page = self.page(for: account)
        do {
            if !draft.stale, let rows = try await ChatReader.run("peek", on: page.webView)["chats"] as? [JSONObject],
               DraftQueue.newerInList(draft, rows: rows) { return .stale }
            let read = try await ChatReader.inChat("read", on: page, chat: draft.chat)
            let lastIn = (read["messages"] as? [JSONObject])?.last { $0["fromMe"] as? Bool == false }
            if !draft.stale, DraftQueue.key(lastIn) != draft.lastIn { return .stale }
            let chat = read["chat"] as? String ?? draft.chat
            _ = try await typeReply(draft.text, chat: chat, in: account)
            let pressed = try await page.webView.callAsyncJavaScript(Self.pressSend, arguments: ["chat": chat, "text": draft.text],
                                                                     in: nil, contentWorld: .defaultClient) as? String
            switch pressed {
            case "sent": return .sent
            case "waiting": return .failed("Chat Shelf couldn't press Send in WhatsApp. Your reply is in the chat's message box: open the chat and press Send there.")
            default: return .failed("Chat Shelf couldn't send: \(pressed ?? "WhatsApp gave no answer").")
            }
        } catch let error as AgentError {
            switch error.code {
            case "busy": return .failed("The message box in \(draft.chat) already has text. Open the chat, send or clear it, then try again.")
            case "not_ready": return .failed("WhatsApp in \(account.name) is still loading. Try again in a minute.")
            case "signed_out": return .failed("\(account.name) is signed out of WhatsApp. Link it again, then try again.")
            case "not_found": return .failed("Chat Shelf can't find \(draft.chat) in WhatsApp's chat list. Open the chat in WhatsApp, then try again.")
            default: return .failed("Chat Shelf couldn't send: \(error.message)")
            }
        } catch {
            return .failed("Chat Shelf couldn't send: \(error.localizedDescription)")
        }
    }

    /// Shows the draft's account with its chat open, leaving the Drafts page.
    func openDraftChat(_ id: UUID) async {
        guard let draft = drafts.first(where: { $0.id == id }), let account = state.book.account(draft.account) else { return }
        select(account.id)
        let page = self.page(for: account)
        let failed = await AgentRouter.oneAtATime { () async -> Bool in
            (try? await ChatReader.inChat("read", on: page, chat: draft.chat, limit: 1)) == nil
        }
        if failed { draftProblems[id] = "Chat Shelf couldn't open \(draft.chat). Find it in WhatsApp's chat list." }
    }

    /// Presses WhatsApp's send for the reply just typed: only in the chat it was typed in, and only when the box holds
    /// exactly that reply. Answers "sent", "waiting" (still in the box) or why it didn't press.
    /// shortcut: the send button's label and icon names are WhatsApp's, not a public interface; Enter is the fallback.
    static let pressSend = """
    const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
    const flat = (s) => (s || "").replace(/\\s+/g, " ").trim();
    const header = document.querySelector('#main header span[title], #main header span[dir="auto"]');
    const open = header ? (header.getAttribute("title") || header.textContent || "").trim() : "";
    const box = document.querySelector('#main footer [contenteditable="true"]');
    if (open !== chat || !box) { return "the chat was closed"; }
    if (flat(box.innerText) !== flat(text)) { return "the message box doesn't hold just this reply"; }
    const sent = () => document.querySelectorAll("#main .message-out").length;
    const before = sent();
    const labelled = Array.from(document.querySelectorAll("#main footer [aria-label]"))
      .find((el) => /^(send|enviar)$/i.test((el.getAttribute("aria-label") || "").trim()));
    const icon = document.querySelector('#main footer [data-icon="send"], #main footer [data-icon="wds-ic-send-filled"]');
    const button = labelled || (icon && (icon.closest('button, [role="button"]') || icon));
    if (button) {
      button.click();
    } else {
      box.focus();
      box.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true }));
    }
    // WhatsApp empties the box and shows the message as soon as it sends.
    for (let i = 0; i < 50; i++) {
      if (sent() > before || !flat(box.innerText)) { return "sent"; }
      await sleep(100);
    }
    return "waiting";
    """
}
