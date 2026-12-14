import WebKit

/// Reads chats from a WhatsApp Web page and types replies into its message box.
/// It never presses send: there is no code here that sends a message.
/// shortcut: WhatsApp Web's page layout is not a public interface. If WhatsApp changes it,
/// these lookups fail with a clear "not_ready" or "invalid" error instead of guessing; update the selectors then.
@MainActor
enum ChatReader {
    /// Runs one operation ("list", "read" or "draft") in the page, in its own script world,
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
        var result: JSONObject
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
            // WhatsApp itself opened this number's chat (openState refuses a header with another number), so it is Chat Shelf's
            // own reading even when the header shows a contact or business name and the page gives no @c.us address.
            if !(result["number"] is String) { result["number"] = "+" + digits }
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

    /// What the page's messages are, shared by the reader and the Drafts page's Send: each message row, whose own
    /// message it is, and the chat's number. No text leaves the page from here except through the operations.
    /// shortcut: WhatsApp's message id ("true_" for the account's own), its tick icons and labels are not a public interface.
    /// The reader fails loudly ("invalid") when they disagree, instead of passing John's messages off as theirs.
    static let helpers = """
    const flat = (s) => (s || "").replace(/\\s+/g, " ").trim();
    const MARKS = /[\\u200e\\u200f\\u202a-\\u202e\\u2066-\\u2069]/g;  // invisible direction marks
    const TIME = /^\\d{1,2}:\\d{2}(\\s?[ap]\\.?\\s?m\\.?)?$/i;
    function messageRows() {
      const main = document.querySelector("#main");
      if (!main) { return []; }
      const rows = Array.from(main.querySelectorAll('[role="row"]'));
      // WhatsApp's own notices ("messages are end-to-end encrypted", disappearing messages on) carry a message id on the
      // live page (2026-12-08), so they would pass for an unreadable message from the other side.
      const notice = (row) => !!row.querySelector('[data-testid="system_message"]') && !row.querySelector('[data-testid="msg-container"]');
      return rows.length ? rows.filter((row) => !notice(row)) : Array.from(main.querySelectorAll("[data-pre-plain-text]"));
    }
    // WhatsApp's id for the message: "true_<chat>@c.us_<id>" when the account sent it, "false_..." when the other side did.
    function keyOf(row) {
      const el = row.matches("[data-id]") ? row : row.querySelector("[data-id]") || (row.getAttribute("role") === "row" ? null : row.closest("[data-id]"));
      return el ? el.getAttribute("data-id") || "" : "";
    }
    // A sent, delivered, read or waiting tick: only the account's own messages (and chat-list lines) have one.
    // Live page (2026-12-07): an icon drawn as an SVG titled "wds-ic-read" with the label " Read ".
    function ticked(el) {
      return Array.from(el.querySelectorAll("[data-icon], [aria-label], svg title")).some((x) => {
        const icon = x.tagName.toLowerCase() === "title" ? x.textContent || "" : x.getAttribute("data-icon") || "";
        return (/check|^(msg|status)-time$|^wds-ic-(read|delivered|sent|pending|msg-time|clock)/.test(icon) && !/box|poll|circle/.test(icon))
          || /^\\s*(sent|delivered|read|pending|enviado|entregado|le[ií]do|pendiente)\\s*$/i.test(x.getAttribute("aria-label") || "");
      });
    }
    // Whose message WhatsApp's id says it is, in its older form ("true_..." for the account's own); null when it says nothing,
    // as on the live page (2026-12-07), where the sent tick decides. (Not the hidden "You:" label: a reply quoting John may have one.)
    function said(row) {
      const prefix = /^(true|false)_/.exec(keyOf(row));
      return prefix ? prefix[1] === "true" : null;
    }
    function isMine(row) {
      const own = said(row);
      return own !== null ? own : ticked(row) || !!(row.closest(".message-out") || row.querySelector(".message-out"));
    }
    // The account's own messages showing (WhatsApp's ids, else their time and start of text), to spot one just sent.
    function sentMark() {
      return messageRows().filter(isMine).map((row) => keyOf(row) || flat(row.textContent).slice(0, 80));
    }
    // Sent only when the newest own message is one that wasn't there before: older ones loading or unloading don't count.
    function sentSince(before) {
      const now = sentMark();
      return now.length > 0 && !before.includes(now[now.length - 1]);
    }
    """

    static let script = """
    const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
    const fail = (code, message) => ({ ok: false, code: code, message: message });
    \(helpers)
    const signedOut = !!document.querySelector('\(Bridge.signedOutSelector)');
    const notReady = signedOut
      ? fail("signed_out", "this account is signed out of WhatsApp: it shows the QR code. John needs to link it again in Chat Shelf.")
      : fail("not_ready", "WhatsApp is not showing its chat list in this account yet. It may still be loading. Try again in a minute.");
    // John's key presses on the page, so a chat is never switched under his typing.
    if (!document.chatShelfKeys) {
      document.chatShelfKeys = true;
      document.addEventListener("keydown", (e) => { if (e.isTrusted) { document.chatShelfKeyAt = Date.now(); } }, true);
    }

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
      const plain = (name || "").replace(MARKS, "").trim();
      // The row's time ("14:52", "Yesterday", "12/5/2026"), so two identical "ok"s are told apart.
      const when = Array.from(row.querySelectorAll("span, div")).filter((el) => !el.children.length)
        .map((el) => (el.textContent || "").replace(MARKS, "").trim())
        .find((t) => TIME.test(t) || /^(yesterday|ayer|today|hoy|(mon|tues|wednes|thurs|fri|satur|sun)day|lunes|martes|mi[eé]rcoles|jueves|viernes|s[aá]bado|domingo|\\d{1,2}\\/\\d{1,2}\\/\\d{2,4})$/i.test(t));
      // The last line is John's own when it shows a sent tick. The number only when the chat's name is one;
      // shortcut: a group is known only by WhatsApp's default group picture, so a group with its own picture reads as not a group.
      return { name: name, preview: preview, unread: unread, lastFromMe: ticked(row), lastTime: when || null,
        number: /^\\+[\\d\\s().-]+$/.test(plain) ? "+" + plain.replace(/\\D/g, "") : null,
        isGroup: !!row.querySelector('[data-icon*="group"]') };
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
        const now = messageRows().length;
        still = now === last ? still + 1 : 0;
        last = now;
        await sleep(100);
      }
    }
    // Before switching chats: never while John has text in a box or typed in the last 3 s (waits up to 10 s for him to stop).
    async function johnFree() {
      for (let i = 0; i < 20; i++) {
        if (Array.from(document.querySelectorAll('[contenteditable="true"]')).some((box) => flat(box.innerText))) {
          return fail("busy", "a message box or the search in this account already has text (\\"" + (openName() || "no chat") +
            "\\" is open), maybe John is typing. Chat Shelf did not switch chats. Nothing was changed.");
        }
        if (Date.now() - (document.chatShelfKeyAt || 0) > 3000) { return null; }
        await sleep(500);
      }
      return fail("busy", "John is typing in this account's WhatsApp. Chat Shelf did not switch chats. Nothing was changed. Try again in a minute.");
    }
    // A number with its + country code also matches a chat WhatsApp shows under that number written another way.
    const number = /^\\+[\\d\\s().-]+$/.test(chat.trim()) ? chat.replace(/\\D/g, "") : "";
    const sameNumber = (name) => {
      const plain = name.replace(MARKS, "").trim();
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
      const busy = await johnFree();
      if (busy) { return busy; }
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
    function leafTexts(row) {
      return Array.from(row.querySelectorAll("span, div")).filter((el) => !el.children.length)
        .map((el) => (el.textContent || "").replace(MARKS, "").trim()).filter(Boolean);
    }
    // What kind of message it is, for a placeholder such as "[voice note 0:19]". A message with text only checks for a
    // big picture (a photo with a caption): a quoted reply's small video or voice icon is not its own.
    function mediaOf(row, captioned) {
      // Icon names, test ids, SVG titles and labels ("ptt_audio_body", "Voice message" on the live page).
      const icons = captioned ? "" : Array.from(row.querySelectorAll("[data-icon], [data-testid], [aria-label], svg title")).map((el) =>
        el.tagName.toLowerCase() === "title" ? el.textContent : [el.getAttribute("data-icon"), el.getAttribute("data-testid"), el.getAttribute("aria-label")].join(" ")).join(" ");
      const clocks = leafTexts(row).filter((t) => TIME.test(t));
      if ((!captioned && row.querySelector("audio")) || /audio-play|ptt|voice/i.test(icons)) {
        return "voice note" + (clocks.length > 1 ? " " + clocks[0] : "");  // its length shows before the time
      }
      if (/document|audio-file/.test(icons)) {
        const name = leafTexts(row).find((t) => /\\.[a-z0-9]{2,5}$/i.test(t) && !TIME.test(t));
        return "document" + (name ? ": " + name : "");
      }
      if ((!captioned && row.querySelector("video")) || /video|media-play|gif/.test(icons)) { return "video"; }
      const big = Array.from(row.querySelectorAll("img")).map((img) => {
        const box = img.getBoundingClientRect();
        // Laid out size, else the picture's own (a page not on screen may not be laid out).
        return { w: box.width || img.width || img.naturalWidth || 0, h: box.height || img.height || img.naturalHeight || 0 };
      }).find((b) => b.w >= 100);
      if (big) { return Math.abs(big.w - big.h) < 4 && big.w <= 200 ? "sticker" : "photo"; }
      if (/location/.test(icons)) { return "location"; }
      return "";
    }
    // Which side of the chat a message sits on, where the page is laid out: John's own sit on the right.
    function side(row) {
      const outer = row.getBoundingClientRect();
      const inner = row.querySelector("[data-pre-plain-text], img, audio, video");
      const box = inner && inner.getBoundingClientRect();
      if (!box || !box.width || outer.width < 100) { return ""; }
      const left = box.left - outer.left, right = outer.right - box.right;
      return left > right + 40 ? "right" : right > left + 40 ? "left" : "";
    }
    // The page's shape around a message (no text, digits as 9), for the "can't tell" error.
    function shape(row) {
      return JSON.stringify({ ids: Array.from(row.querySelectorAll("[data-id]")).concat(row.matches("[data-id]") ? [row] : [])
          .map((el) => (el.getAttribute("data-id") || "").replace(/\\d/g, "9").slice(0, 30)),
        icons: Array.from(row.querySelectorAll("[data-icon]")).map((el) => el.getAttribute("data-icon")),
        labels: Array.from(row.querySelectorAll("[aria-label]")).map((el) => el.getAttribute("aria-label") || "").filter((l) => l.length <= 12),
        side: side(row) });
    }
    function messages() {
      const list = [];
      for (const row of messageRows()) {
        const pre = row.matches("[data-pre-plain-text]") ? row : row.querySelector("[data-pre-plain-text]");
        const head = pre ? /^\\[(.*?)\\]\\s*(.*?):\\s*$/.exec(pre.getAttribute("data-pre-plain-text") || "") : null;
        // A reply carries a quote of the earlier message above its own text: the message's own text is the last one.
        const texts = pre ? Array.from(pre.querySelectorAll(".selectable-text")).filter((el) => !el.parentElement.closest(".selectable-text")) : [];
        const body = pre ? texts[texts.length - 1] || pre : null;
        let text = body ? (body.innerText || "").trim() : "";
        const key = keyOf(row), whose = said(row);
        // A link preview's picture is not a photo: a message with a link keeps its text only.
        const media = !text || !row.querySelector("a[href]") ? mediaOf(row, !!text) : "";
        if (media) { text = ("[" + media + "] " + text).trim(); }
        if (!text) {
          if (!key) { continue; }  // a date line or WhatsApp's own notice: no message id
          text = "[message Chat Shelf can't show: open the chat]";
        }
        const clocks = leafTexts(row).filter((t) => TIME.test(t));
        list.push({ row: row, key: key, sender: head ? head[2] : "", time: head ? head[1] : clocks.length ? clocks[clocks.length - 1] : "",
          text: text, media: media, said: whose, ticked: ticked(row) });
      }
      // John's own: WhatsApp's id says so; without one, a sent tick, or the sender name of a ticked message.
      const own = new Set(list.filter((m) => m.said === null && m.ticked && m.sender).map((m) => m.sender));
      for (const m of list) {
        m.fromMe = m.said !== null ? m.said : m.ticked || own.has(m.sender) || !!(m.row.closest(".message-out") || m.row.querySelector(".message-out"));
      }
      const wrong = list.find((m) => m.ticked && !m.fromMe)
        || (!list.some((m) => m.fromMe) ? list.find((m) => side(m.row) === "right") : null);
      if (wrong) {
        return fail("invalid", "Chat Shelf can't tell John's own messages from theirs in \\"" + (openName() || "") + "\\": WhatsApp's page " +
          "may have changed. Nothing was changed; tell John. Page shape: " + shape(wrong.row));
      }
      return list;
    }
    // The chat's WhatsApp address from WhatsApp's own message ids ("50687349268@c.us", "...@g.us" for a group, "...@lid" for
    // a hidden id), and its number only from an @c.us address: never from the chat's name, which a contact name can fake.
    // The live page (2026-12-07) gives message ids without the address, so this finds none there: all three are null.
    function chatId(list) {
      for (const m of list) {
        const jid = /^(?:true|false)_([^_@]+@[a-z.]+)_/.exec(m.key);
        if (jid) {
          const phone = /^(\\d{6,15})@c\\.us$/.exec(jid[1]);
          return { jid: jid[1], number: phone ? "+" + phone[1] : null, isGroup: /@g\\.us$/.test(jid[1]) };
        }
      }
      return { jid: null, number: null, isGroup: null };
    }

    // The page's structure around the last chat-list rows and the open chat's last messages: attribute names, WhatsApp's ids
    // and short labels, digits as 9, no message text. For fixing Chat Shelf when WhatsApp changes its page.
    if (op === "inspect") {
      const mask = (v) => (v || "").replace(/\\d/g, "9").slice(0, 40);
      const attrs = (el) => Array.from(el.attributes).filter((a) => a.name.startsWith("data-") || a.name === "role"
        || (a.name === "aria-label" && a.value.length <= 15)).map((a) => a.name + "=" + mask(a.value));
      const inside = (el) => ({
        attrs: Array.from(new Set(Array.from(el.querySelectorAll("*")).flatMap(attrs))).slice(0, 40),
        svgTitles: Array.from(el.querySelectorAll("svg title")).map((t) => (t.textContent || "").slice(0, 20)),
        classes: Array.from(new Set(Array.from(el.querySelectorAll("[class]")).flatMap((x) => String(x.className.baseVal ?? x.className).split(/\\s+/))
          .filter((c) => /^[a-z]+(-[a-z]+)+$/.test(c)))).slice(0, 20) });
      const up = (el) => { const out = []; for (let n = el.parentElement, i = 0; n && i < 4; n = n.parentElement, i++) { out.push(attrs(n)); } return out; };
      const list = rows() || [];
      return { listRows: list.slice(0, 3).map((row) => Object.assign({ self: attrs(row), up: up(row) }, inside(row))),
        messageRows: messageRows().slice(-4).map((row) => Object.assign({ self: attrs(row), up: up(row), side: side(row) }, inside(row))) };
    }

    if (op === "list") {
      const list = rows();
      if (!list) { return notReady; }
      return { chats: list.map(rowInfo).filter((c) => c.name).slice(0, limit), open: openName() };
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
      const list = messages();
      if (list.ok === false) { return list; }
      const id = chatId(list);
      return { chat: opened.name, number: id.number, jid: id.jid, isGroup: id.isGroup, draft: draft,
        messages: list.slice(-limit).map((m) => Object.assign({ fromMe: m.fromMe, sender: m.sender, time: m.time, text: m.text },
          m.media ? { media: m.media } : {})) };
    }
    if (op === "draft") {
      const box = composer();
      if (!box) { return fail("not_ready", "the message box in \\"" + opened.name + "\\" was not found. Nothing was typed."); }
      if ((box.innerText || "").trim()) {
        return fail("busy", "the message box in \\"" + opened.name + "\\" already has text, maybe John is typing. Nothing was changed.");
      }
      if (here) { await settled(); }  // a chat that just loaded is still showing its earlier messages
      const before = sentMark();
      box.focus();
      const range = document.createRange();
      range.selectNodeContents(box);
      range.collapse(false);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      // A line break goes in as the Shift+Enter kind ("insertLineBreak"), never as Enter or a key press: Enter sends in WhatsApp.
      const lines = text.split("\\n");
      for (let i = 0; i < lines.length && !sentSince(before); i++) {
        if (i > 0) { document.execCommand("insertLineBreak"); }
        if (lines[i]) { document.execCommand("insertText", false, lines[i]); }
      }
      await sleep(150);
      if (sentSince(before)) {
        return fail("sent", "WhatsApp sent a message while the reply was being typed in \\"" + opened.name + "\\". Do not try again; tell John.");
      }
      // WhatsApp turns a line typed as "- " (maybe "* " or "1. " too) into a list item as it goes in (and may carry the mark to the next line), so list marks are left out of the match.
      const plain = (s) => (s || "").replace(/^[^\\S\\n]*(?:(?:[-*•]|\\d+\\.)[^\\S\\n]+)+/gm, "").replace(/\\s+/g, " ").trim();
      if (!plain(box.innerText).includes(plain(text))) {
        return fail("invalid", "the reply did not appear in the message box of \\"" + opened.name + "\\".");
      }
      return { chat: opened.name, drafted: true, sent: false };
    }
    return fail("usage", "unknown operation " + op);
    """
}
