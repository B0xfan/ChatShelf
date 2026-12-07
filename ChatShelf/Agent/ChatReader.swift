import WebKit

/// Reads chats from a WhatsApp Web page and types replies into its message box.
/// It never presses send: there is no code here that sends a message.
/// shortcut: WhatsApp Web's page layout is not a public interface. If WhatsApp changes it,
/// these lookups fail with a clear "not_ready" or "invalid" error instead of guessing; update the selectors then.
@MainActor
enum ChatReader {
    /// Runs one operation ("list", "peek", "read" or "draft") in the page, in its own script world,
    /// apart from WhatsApp's own scripts.
    /// With `here` (a chat's name), "read" and "draft" use the open chat, only if it is still that one, instead of opening one.
    static func run(_ op: String, on webView: WKWebView, chat: String = "", text: String = "", limit: Int = 30, here: String = "") async throws -> JSONObject {
        let result = try await webView.callAsyncJavaScript(script, arguments: ["op": op, "chat": chat, "text": text, "limit": limit, "here": here],
                                                           in: nil, contentWorld: .defaultClient)
        guard let object = result as? JSONObject else { throw AgentError.invalid("the page gave no answer") }
        if object["ok"] as? Bool == false {
            let code = object["code"] as? String ?? "invalid"
            throw AgentError(code: code, message: object["message"] as? String ?? "failed", exit: AgentError.exitCodes[code] ?? 1)
        }
        return object
    }

    /// Runs "read" or "draft" in a chat. A chat given as a phone number with its + country code that the chat list
    /// doesn't show is opened first at WhatsApp's send?phone= address (the page loads again), which types and sends nothing.
    static func inChat(_ op: String, on page: AccountPage, chat: String, text: String = "", limit: Int = 30) async throws -> JSONObject {
        let id = ObjectIdentifier(page.webView)
        let result: JSONObject
        do {
            result = try await run(op, on: page.webView, chat: chat, text: text, limit: limit)
        } catch let error as AgentError where error.code == "not_found" {
            guard let digits = WebAddress.phoneDigits(chat) else { throw error }
            // The page loads again, so never while John is part way through something: text in any box other than
            // the reply an agent just typed, or a chat open without its message box (a voice note being recorded).
            let busy = (try? await page.webView.callAsyncJavaScript(working, arguments: ["ours": lastDraft[id] ?? ""],
                                                                     in: nil, contentWorld: .defaultClient)) as? Bool
            if busy != false {
                throw AgentError(code: "busy", message: "John may be typing or recording in this account. Opening \(chat) would load WhatsApp again and lose it. Nothing was changed.", exit: 1)
            }
            let opened = try await openNumber(digits, on: page)
            result = try await run(op, on: page.webView, chat: chat, text: text, limit: limit, here: opened)
        }
        if op == "draft" { lastDraft[id] = text }
        return result
    }

    /// The last reply typed in each page, so that box's text is not taken for John's typing.
    private static var lastDraft: [ObjectIdentifier: String] = [:]

    private static let working = """
    const flat = (s) => (s || "").replace(/\\s+/g, " ").trim();
    const reply = document.querySelector('#main footer [contenteditable="true"]');
    if (document.querySelector("#main") && !reply) { return true; }
    return Array.from(document.querySelectorAll('[contenteditable="true"]'))
      .some((box) => flat(box.innerText) && !(box === reply && flat(box.innerText) === flat(ours)));
    """

    /// Loads WhatsApp's chat with the number and answers the name its header shows.
    private static func openNumber(_ digits: String, on page: AccountPage) async throws -> String {
        let webView = page.webView
        // Marks the page showing now, so the wait below only looks at the one that loads next.
        _ = try? await webView.callAsyncJavaScript("document.chatShelfOldPage = true", arguments: [:], in: nil, contentWorld: .defaultClient)
        page.openChat(phone: digits)
        var shown = "", held = 0
        for _ in 0..<90 {   // up to 45 s: WhatsApp Web loads again from the start
            try? await Task.sleep(nanoseconds: 500_000_000)
            let state = (try? await webView.callAsyncJavaScript(openState, arguments: ["number": digits], in: nil, contentWorld: .defaultClient)) as? String ?? ""
            if state.hasPrefix("open:") { return String(state.dropFirst(5)) }
            if state == "touched" {
                throw AgentError(code: "busy", message: "John used the WhatsApp page while the chat with +\(digits) was opening. Nothing was typed.", exit: 1)
            }
            if state.hasPrefix("other:") {
                throw AgentError.invalid("WhatsApp opened \(state.dropFirst(6)) instead of +\(digits). Nothing was typed.")
            }
            if state == "signed_out" {
                throw AgentError(code: "signed_out", message: "this account is signed out of WhatsApp: it shows the QR code. John needs to link it again in Chat Shelf.", exit: 1)
            }
            // A box with a button that stays 15 s is WhatsApp's answer, such as "Phone number shared via url is invalid.";
            // its "Starting chat" box is gone well before that.
            held = state.hasPrefix("box:") && state == shown ? held + 1 : 0
            shown = state
            if held >= 30 {
                throw AgentError.notFound("WhatsApp could not open a chat with +\(digits). It says: \"\(state.dropFirst(4))\" The number may not be on WhatsApp. Nothing was typed.")
            }
        }
        // Not "not_ready": that code is retried, and every try would load WhatsApp again.
        throw AgentError(code: "timeout", message: "WhatsApp did not open a chat with +\(digits) within 45 seconds. Nothing was typed. Try again in a few minutes.", exit: 1)
    }

    private static let openState = """
    if (document.chatShelfOldPage) { return "old"; }
    // A click or key press by John on the new page means the chat that opens may be one he chose.
    if (document.chatShelfTouched === undefined) {
      document.chatShelfTouched = false;
      for (const type of ["pointerdown", "keydown"]) {
        document.addEventListener(type, (e) => { if (e.isTrusted) { document.chatShelfTouched = true; } }, true);
      }
    }
    if (document.chatShelfTouched) { return "touched"; }
    if (!document.querySelector("#pane-side") && document.querySelector('\(Bridge.signedOutSelector)')) { return "signed_out"; }
    const header = document.querySelector('#main header span[title], #main header span[dir="auto"]');
    // WhatsApp may wrap a number in invisible direction marks.
    const name = header ? (header.getAttribute("title") || header.textContent || "").replace(/[\\u200e\\u200f\\u202a-\\u202e\\u2066-\\u2069]/g, "").trim() : "";
    if (name && document.querySelector('#main footer [contenteditable="true"]')) {
      // A saved contact shows its name; a header that is a number must be this number.
      return /^\\+/.test(name) && name.replace(/\\D/g, "") !== number ? "other:" + name : "open:" + name;
    }
    const box = Array.from(document.querySelectorAll('[role="dialog"]')).find((d) => d.querySelector("button"));
    return box ? "box:" + (box.innerText || "").replace(/\\s+/g, " ").trim() : "";
    """

    static let script = """
    const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
    const fail = (code, message) => ({ ok: false, code: code, message: message });
    const signedOut = !!document.querySelector('\(Bridge.signedOutSelector)');
    const notReady = signedOut
      ? fail("signed_out", "this account is signed out of WhatsApp: it shows the QR code. John needs to link it again in Chat Shelf.")
      : fail("not_ready", "WhatsApp is not showing its chat list in this account yet. It may still be loading. Try again in a minute.");

    function rows() {
      const pane = document.querySelector("#pane-side");
      if (!pane) { return null; }
      let found = pane.querySelectorAll('[role="listitem"]');
      if (!found.length) { found = pane.querySelectorAll('[role="row"]'); }
      return Array.from(found);
    }
    function rowInfo(row) {
      const titled = Array.from(row.querySelectorAll("span[title]"));
      const name = titled.length ? titled[0].getAttribute("title") : "";
      const preview = titled.length > 1 ? titled[titled.length - 1].getAttribute("title") : "";
      const badge = Array.from(row.querySelectorAll("[aria-label]")).find((el) => /unread|no le[ií]d|não lid/i.test(el.getAttribute("aria-label")));
      const unread = badge ? (parseInt(badge.textContent, 10) || 1) : 0;
      return { name: name, preview: preview, unread: unread };
    }
    function openName() {
      const header = document.querySelector('#main header span[title], #main header span[dir="auto"]');
      return header ? (header.getAttribute("title") || header.textContent || "").trim() : null;
    }
    // A chat just opened shows its header and newest message before the earlier ones: wait until there is
    // more than one message and the count holds still for 0.8 s (at most 4 s), so a read gets the whole history WhatsApp shows.
    async function settled() {
      let last = -1;
      for (let i = 0, still = 0; i < 40 && (still < 8 || last <= 1); i++) {
        const now = document.querySelectorAll("#main [data-pre-plain-text]").length;
        still = now === last ? still + 1 : 0;
        last = now;
        await sleep(100);
      }
    }
    // A number with its + country code also matches a chat WhatsApp shows under that number written another way.
    const number = /^\\+[\\d\\s().-]+$/.test(chat.trim()) ? chat.replace(/\\D/g, "") : "";
    const sameNumber = (name) => {
      const plain = name.replace(/[\\u200e\\u200f\\u202a-\\u202e\\u2066-\\u2069]/g, "").trim();  // invisible direction marks
      return !!number && /^\\+/.test(plain) && plain.replace(/\\D/g, "") === number;
    };
    async function open(chat) {
      const list = rows();
      if (!list) { return notReady; }
      const named = list.map((row) => ({ row: row, name: rowInfo(row).name }));
      // Whole names only: a partial match could put a reply in the wrong person's chat.
      let matches = named.filter((m) => m.name === chat);
      if (!matches.length) { matches = named.filter((m) => m.name.toLowerCase() === chat.toLowerCase()); }
      if (!matches.length) { matches = named.filter((m) => sameNumber(m.name)); }
      if (!matches.length) {
        const shown = openName();
        if (shown && (shown.toLowerCase() === chat.toLowerCase() || sameNumber(shown))) { return { name: shown }; }
        return fail("not_found", "no chat named \\"" + chat + "\\" in the chats WhatsApp shows. Run `chatshelf chats list`, " +
          "or give a phone number with its + country code to start a new chat.");
      }
      if (matches.length > 1) {
        return fail("invalid", "more than one chat is named \\"" + chat + "\\". Nothing was opened.");
      }
      const name = matches[0].name;
      if (openName() === name) { return { name: name }; }
      // Press on the name itself: WhatsApp's open handler sits below the row's wrapper, and events only bubble up.
      const target = matches[0].row.querySelector("span[title]") || matches[0].row;
      for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup", "click"]) {
        const Kind = type.startsWith("pointer") ? PointerEvent : MouseEvent;
        target.dispatchEvent(new Kind(type, { bubbles: true, cancelable: true }));
      }
      for (let i = 0; i < 50; i++) {
        if (openName() === name) { return { name: name }; }
        await sleep(100);
      }
      return fail("invalid", "could not open the chat \\"" + name + "\\".");
    }
    function messages(max) {
      const nodes = Array.from(document.querySelectorAll("#main [data-pre-plain-text]"));
      return nodes.slice(-max).map((node) => {
        const pre = /^\\[(.*?)\\]\\s*(.*?):\\s*$/.exec(node.getAttribute("data-pre-plain-text") || "");
        const body = node.querySelector(".selectable-text") || node;
        return { fromMe: !!node.closest(".message-out"), sender: pre ? pre[2] : "", time: pre ? pre[1] : "", text: (body.innerText || "").trim() };
      });
    }
    function sentCount() { return document.querySelectorAll("#main .message-out").length; }

    if (op === "list") {
      const list = rows();
      if (!list) { return notReady; }
      return { chats: list.map(rowInfo).filter((c) => c.name).slice(0, limit), open: openName() };
    }
    // For the Drafts page: the list as "list" gives it, plus whether the last message is John's own (it shows a sent tick).
    // shortcut: the tick's icon names are WhatsApp's, not a public interface; if they change, John's own messages read as theirs.
    if (op === "peek") {
      const list = rows();
      if (!list) { return notReady; }
      return { chats: list.map((row) => Object.assign(rowInfo(row), {
        mine: !!row.querySelector('[data-icon*="dblcheck"], [data-icon$="-check"], [data-icon="status-time"], [data-icon="msg-time"]') })) };
    }
    const composer = () => document.querySelector('#main footer [contenteditable="true"]');
    const opened = here ? (openName() === here && !document.chatShelfTouched ? { name: here }
      : fail("busy", "the chat \\"" + here + "\\" was closed or John used the page while it opened. Nothing was typed.")) : await open(chat);
    if (opened.ok === false) { return opened; }
    if (op === "read") {
      await settled();
      if (openName() !== opened.name) { return fail("invalid", "the chat \\"" + opened.name + "\\" was closed while it was being read."); }
      // WhatsApp's box holds one paragraph per line, and innerText puts a blank line between paragraphs: read it line by line.
      const box = composer(), blocks = box ? Array.from(box.children).filter((el) => el.tagName === "P") : [];
      const draft = !box ? "" : blocks.length ? blocks.map((p) => (p.innerText || "").replace(/\\n$/, "")).join("\\n")
        : (box.innerText || "").replace(/\\n+$/, "");
      return { chat: opened.name, messages: messages(limit), draft: draft };
    }
    if (op === "draft") {
      const box = composer();
      if (!box) { return fail("not_ready", "the message box in \\"" + opened.name + "\\" was not found. Nothing was typed."); }
      if ((box.innerText || "").trim()) {
        return fail("busy", "the message box in \\"" + opened.name + "\\" already has text, maybe John is typing. Nothing was changed.");
      }
      if (here) { await settled(); }  // a chat that just loaded is still showing its earlier messages
      const before = sentCount();
      box.focus();
      const range = document.createRange();
      range.selectNodeContents(box);
      range.collapse(false);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      // A line break goes in as the Shift+Enter kind ("insertLineBreak"), never as Enter or a key press: Enter sends in WhatsApp.
      const lines = text.split("\\n");
      for (let i = 0; i < lines.length && sentCount() === before; i++) {
        if (i > 0) { document.execCommand("insertLineBreak"); }
        if (lines[i]) { document.execCommand("insertText", false, lines[i]); }
      }
      await sleep(150);
      if (sentCount() !== before) {
        return fail("sent", "WhatsApp sent a message while the reply was being typed in \\"" + opened.name + "\\". Do not try again; tell John.");
      }
      const typed = (box.innerText || "").replace(/\\s+/g, " ").trim();
      if (!typed.includes(text.replace(/\\s+/g, " ").trim())) {
        return fail("invalid", "the reply did not appear in the message box of \\"" + opened.name + "\\".");
      }
      return { chat: opened.name, drafted: true, sent: false };
    }
    return fail("usage", "unknown operation " + op);
    """
}
