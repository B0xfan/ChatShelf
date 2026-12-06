import WebKit

/// Reads chats from a WhatsApp Web page and types replies into its message box.
/// It never presses send: there is no code here that sends a message.
/// shortcut: WhatsApp Web's page layout is not a public interface. If WhatsApp changes it,
/// these lookups fail with a clear "not_ready" or "invalid" error instead of guessing; update the selectors then.
@MainActor
enum ChatReader {
    /// Runs one operation ("list", "read" or "draft") in the page, in its own script world,
    /// apart from WhatsApp's own scripts.
    static func run(_ op: String, on webView: WKWebView, chat: String = "", text: String = "", limit: Int = 30) async throws -> JSONObject {
        let result = try await webView.callAsyncJavaScript(script, arguments: ["op": op, "chat": chat, "text": text, "limit": limit],
                                                           in: nil, contentWorld: .defaultClient)
        guard let object = result as? JSONObject else { throw AgentError.invalid("the page gave no answer") }
        if object["ok"] as? Bool == false {
            let code = object["code"] as? String ?? "invalid"
            throw AgentError(code: code, message: object["message"] as? String ?? "failed", exit: AgentError.exitCodes[code] ?? 1)
        }
        return object
    }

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
    async function open(chat) {
      const list = rows();
      if (!list) { return notReady; }
      const named = list.map((row) => ({ row: row, name: rowInfo(row).name }));
      // Whole names only: a partial match could put a reply in the wrong person's chat.
      let matches = named.filter((m) => m.name === chat);
      if (!matches.length) { matches = named.filter((m) => m.name.toLowerCase() === chat.toLowerCase()); }
      if (!matches.length) {
        const shown = openName();
        if (shown && shown.toLowerCase() === chat.toLowerCase()) { return { name: shown }; }
        return fail("not_found", "no chat named \\"" + chat + "\\" in the chats WhatsApp shows. Run `chatshelf chats list`.");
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
    const opened = await open(chat);
    if (opened.ok === false) { return opened; }
    if (op === "read") {
      await settled();
      if (openName() !== opened.name) { return fail("invalid", "the chat \\"" + opened.name + "\\" was closed while it was being read."); }
      return { chat: opened.name, messages: messages(limit) };
    }
    if (op === "draft") {
      const box = document.querySelector('#main footer [contenteditable="true"]');
      if (!box) { return fail("not_ready", "the message box in \\"" + opened.name + "\\" was not found. Nothing was typed."); }
      if ((box.innerText || "").trim()) {
        return fail("busy", "the message box in \\"" + opened.name + "\\" already has text, maybe John is typing. Nothing was changed.");
      }
      const before = sentCount();
      box.focus();
      const range = document.createRange();
      range.selectNodeContents(box);
      range.collapse(false);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      document.execCommand("insertText", false, text);
      await sleep(150);
      const typed = (box.innerText || "").replace(/\\s+/g, " ").trim();
      if (!typed.includes(text.replace(/\\s+/g, " ").trim())) {
        return fail("invalid", "the reply did not appear in the message box of \\"" + opened.name + "\\".");
      }
      return { chat: opened.name, drafted: true, sent: sentCount() !== before };
    }
    return fail("usage", "unknown operation " + op);
    """
}
