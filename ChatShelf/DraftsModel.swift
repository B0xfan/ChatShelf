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
        // Only Playa Pages' own pages get a button: a link from an agent is never a way to send John anywhere else.
        let link = given("note-link").flatMap(DraftQueue.allowedLink)
        let page = self.page(for: account), asked = try args.required("chat")
        let read = try await ChatReader.inChat("read", on: page, chat: asked)
        let chat = read["chat"] as? String ?? asked
        // "They wrote" is always their newest message as read from the chat, never text an agent gives (--their-text is ignored).
        let lastIn = (read["messages"] as? [JSONObject])?.last { $0["fromMe"] as? Bool == false }
        let rows = (try? await ChatReader.run("peek", on: page.webView))?["chats"] as? [JSONObject]
        let draft = Draft(time: Date(), account: account.id, chat: chat, text: text, english: given("english"),
                          theirText: lastIn?["text"] as? String, theirEnglish: lastIn == nil ? nil : given("their-english"),
                          theirTime: DraftQueue.shortTime(lastIn?["time"] as? String),
                          note: given("note"), noteLink: link, agent: args.agent, lastIn: DraftQueue.key(lastIn),
                          preview: rows?.first { $0["name"] as? String == chat }?["preview"] as? String)
        // Checked here, with no wait between this and the save, so John's edit can't change in between.
        guard let added = DraftQueue.adding(draft, to: drafts, editing: editingDraft) else {
            throw AgentError(code: "busy", message: "John has changed the draft waiting for \(chat) himself. Nothing was changed; tell John.", exit: 1)
        }
        // Saved before the agent hears "drafted", so a draft that couldn't be saved is never reported as waiting.
        do { try file.saveDrafts(added.drafts) } catch { throw AgentError.invalid("Chat Shelf couldn't save the draft: \(error.localizedDescription)") }
        drafts = added.drafts
        agentDrafted(args.agent, chat: chat, in: account.id)
        return ["chat": chat, "drafted": true, "sent": false, "waitingIn": "Drafts", "replacedOlderDraft": added.replaced,
                "noteLinkShown": link != nil]
    }

    // MARK: John's clicks

    func discardDraft(_ id: UUID) {
        draftProblems[id] = nil
        if editingDraft == id { editingDraft = nil }
        setDrafts(drafts.filter { $0.id != id })
    }

    /// An edited reply no longer matches its English, so the English goes.
    func editDraft(_ id: UUID, text raw: String) {
        let text = Self.cleanReply(raw)
        guard !text.isEmpty else { return }
        change(id) { draft in
            guard draft.text != text else { return }
            draft.english = nil
            draft.text = text
            draft.editedByJohn = true
        }
    }

    /// Marks drafts whose chat seems to have a newer message, from each account's chat list. Opens nothing.
    /// A heads-up only: Send itself opens the chat and compares their newest message.
    func checkDrafts() async {
        for id in Set(drafts.map(\.account)) {
            guard let webView = pages[id]?.webView,
                  let rows = (try? await ChatReader.run("peek", on: webView))?["chats"] as? [JSONObject] else { continue }
            for draft in drafts where draft.account == id && !draft.stale && DraftQueue.newerInList(draft, rows: rows) {
                change(draft.id) { $0.stale = true }
            }
        }
    }

    enum SendOutcome: Sendable { case sent, gone, newer(String?), failed(String) }

    /// Send: opens the chat, refuses if their newest message isn't the one the draft answers (then shows the warning and
    /// takes that message as seen, so the next press sends unless they write again), types the reply and presses WhatsApp's send.
    func sendDraft(_ id: UUID) async {
        guard let draft = drafts.first(where: { $0.id == id }), !draftsSending.contains(id) else { return }
        guard let account = state.book.account(draft.account) else { return draftProblems[id] = "That account is no longer in Chat Shelf." }
        draftsSending.insert(id)
        draftProblems[id] = nil
        let outcome = await AgentRouter.oneAtATime { () async -> SendOutcome in
            // Looked up again after waiting in line: an agent may have replaced or John discarded it meanwhile.
            guard let current = self.drafts.first(where: { $0.id == id }) else { return .gone }
            return await self.trySend(current, in: account)
        }
        draftsSending.remove(id)
        switch outcome {
        case .sent, .gone: setDrafts(drafts.filter { $0.id != id })
        case .newer(let key): change(id) { $0.stale = true; $0.lastIn = key }
        case .failed(let why): draftProblems[id] = why
        }
    }

    private func trySend(_ draft: Draft, in account: Account) async -> SendOutcome {
        let page = self.page(for: account)
        do {
            let read = try await ChatReader.inChat("read", on: page, chat: draft.chat)
            let lastIn = DraftQueue.key((read["messages"] as? [JSONObject])?.last { $0["fromMe"] as? Bool == false })
            if lastIn != draft.lastIn { return .newer(lastIn) }
            let chat = read["chat"] as? String ?? draft.chat
            _ = try await typeReply(draft.text, chat: chat, in: account)
            let pressed = try await page.webView.callAsyncJavaScript(Self.pressSend, arguments: ["chat": chat],
                                                                     in: nil, contentWorld: .defaultClient) as? String
            switch pressed {
            case "sent": return .sent
            case "cleared": return .failed("Chat Shelf couldn't press Send in WhatsApp, so nothing was sent. Try again, or open the chat and send it there.")
            default: return .failed("Chat Shelf couldn't send: \(pressed ?? "WhatsApp gave no answer"). Check the chat's message box before trying again.")
            }
        } catch let error as AgentError {
            switch error.code {
            case "sent": return .failed("WhatsApp sent part of this reply while it was being typed. Open the chat and check before pressing Send again; discard this draft if it all went out.")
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

    /// Presses WhatsApp's send for the reply just typed (typeReply only types into an empty box), only in the chat it was
    /// typed in. Answers "sent", "cleared" (not sent: the box was emptied again, so a second Send can't send it twice) or why not.
    /// shortcut: the send button's label and icon names are WhatsApp's, not a public interface; Enter is the fallback.
    static let pressSend = """
    const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
    const flat = (s) => (s || "").replace(/\\s+/g, " ").trim();
    const header = document.querySelector('#main header span[title], #main header span[dir="auto"]');
    const open = header ? (header.getAttribute("title") || header.textContent || "").trim() : "";
    const box = document.querySelector('#main footer [contenteditable="true"]');
    if (open !== chat || !box) { return "the chat was closed"; }
    if (!flat(box.innerText)) { return "the reply was not in the message box"; }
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
    box.focus();
    document.execCommand("selectAll");
    document.execCommand("delete");
    return flat(box.innerText) ? "left in the message box" : "cleared";
    """
}
