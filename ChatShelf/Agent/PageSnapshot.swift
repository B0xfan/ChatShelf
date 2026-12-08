import WebKit

/// A copy of an account's WhatsApp page, as it is laid out now, with every name, message, number and photo replaced by
/// made-up text or a grey box. The cloud checks of the iPhone layout load it, so they see WhatsApp's real page structure
/// and styles instead of only FakePage. WhatsApp's own scripts are left out: the copy is a still picture of the page.
/// The copy goes into the public project, so it is refused (invalid) if any name or message read from the page is still in it.
@MainActor
enum PageSnapshot {
    static func take(on webView: WKWebView) async throws -> JSONObject {
        let result = try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .defaultClient)
        guard let object = result as? JSONObject else { throw AgentError.invalid("the page gave no answer") }
        if object["ok"] as? Bool == false {
            let code = object["code"] as? String ?? "invalid"
            throw AgentError(code: code, message: object["message"] as? String ?? "failed", exit: AgentError.exitCodes[code] ?? 1)
        }
        return object
    }

    private static let script = #"""
    const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
    const fail = (code, message) => ({ ok: false, code, message });
    const side = document.getElementById("pane-side");
    if (!side) { return fail("not_ready", "WhatsApp's chat list is not showing (signed out or still loading). Nothing was saved."); }
    if (Array.from(document.querySelectorAll('[contenteditable="true"]')).some((box) => (box.innerText || "").trim())) {
      return fail("busy", "John has text in a WhatsApp box. Nothing was opened or saved.");
    }

    // WhatsApp's own words, kept as they are so the copy reads like the real page. Everything else is made up.
    const labels = new Set(["chats", "archived", "archivados", "unread", "no leídos", "all", "todos", "favourites", "favorites", "groups", "grupos",
      "contacts", "lists", "communities", "channels", "status", "updates", "calls", "settings", "profile", "starred", "starred messages", "new chat",
      "menu", "search", "buscar", "search or start a new chat", "ask meta ai or search", "meta ai", "type a message", "escribe un mensaje",
      "today", "hoy", "yesterday", "ayer", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "back", "close", "attach",
      "send", "voice message", "photo", "video", "gif", "sticker", "document", "location", "you", "online", "typing…", "read", "delivered", "sent",
      "message yourself", "business tools", "catalog", "labels", "get the app", "end-to-end encrypted", "unread messages", "unread message"]);
    // In labels and titles, common words of WhatsApp's buttons stay too ("3 unread messages", "Voice call", "Open chat details").
    const words = new Set([...labels].flatMap((l) => l.split(" ")).concat(["call", "video", "voice", "chat", "details", "open", "new", "missed",
      "ended", "emoji", "emojis", "gifs", "stickers", "camera", "contact", "poll", "event", "mute", "pin", "delete", "mark", "as", "and", "or", "the",
      "a", "an", "of", "to", "with", "for", "in", "on", "is", "info", "more", "options", "button", "message", "messages", "list", "filter", "reply"]));
    const lorem = "lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua".split(" ");
    const fakeWord = (w) => {
      let s = "";
      for (let i = 0; s.length < w.length; i++) { s += lorem[(w.length * 7 + i * 3) % lorem.length]; }
      s = s.slice(0, w.length);
      return w[0] === w[0].toUpperCase() && w[0] !== w[0].toLowerCase() ? s[0].toUpperCase() + s.slice(1) : s;
    };
    // Digits: three or more in a row become 9s (times and counts stay, phone numbers and dates go).
    const digits = (s, run) => s.replace(new RegExp("\\d{" + run + ",}", "g"), (d) => "9".repeat(d.length));
    const fakeText = (s) => labels.has(s.trim().toLowerCase()) ? s : digits(s, 3).replace(/\p{L}+/gu, fakeWord);
    const fakeWords = (s) => labels.has(s.trim().toLowerCase()) ? s : digits(s, 3).replace(/\p{L}+/gu, (w) => words.has(w.toLowerCase()) ? w : fakeWord(w));

    // What must not be in the copy: every name, title and message the page shows.
    const secrets = new Set();
    const collect = () => {
      // Text made only of WhatsApp's own words ("Missed voice call") says nothing about anyone and stays.
      const add = (s) => { s = (s || "").trim(); if ((s.length >= 6 || (s.length >= 4 && s.includes(" "))) && fakeWords(s) !== s) { secrets.add(s); } };
      document.querySelectorAll("span[title], [data-pre-plain-text], .selectable-text, .copyable-text, img[alt]").forEach((el) => {
        add(el.getAttribute("title")); add(el.getAttribute("data-pre-plain-text")); add(el.getAttribute("alt"));
        if (el.matches("span[title], .selectable-text, .copyable-text")) { add(el.textContent); }
      });
    };

    // The row holding the chat list and the open chat side by side, found as the iPhone layout finds it, and the box WhatsApp
    // opens Archived in: the one before the list's that holds something.
    const main = document.getElementById("main");
    const right = main || document.elementFromPoint(innerWidth * 0.8, innerHeight / 2);
    let row = side.parentElement;
    while (row && right && !row.contains(right)) { row = row.parentElement; }
    const paneOf = (el) => { while (el && el.parentElement !== row) { el = el.parentElement; } return el; };
    const drawer = () => {
      if (!row) { return null; }
      const kids = Array.from(row.children), list = kids.indexOf(paneOf(side));
      return list < 0 ? null : kids.slice(0, list).find((c) => c.tagName !== "HEADER" && c.textContent.trim()) || null;
    };
    const press = (el) => {
      for (const type of ["mousedown", "mouseup", "click"]) { el.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, view: window, button: 0 })); }
    };
    const until = async (test, ms) => { for (let t = 0; t < ms && !test(); t += 100) { await sleep(100); } return test(); };

    collect();
    // Archived is opened for the copy and closed again, as WhatsApp's own back arrow does. Not a chat whose last message reads "Archived" (titled).
    const leaf = Array.from((row ? paneOf(side) : side.parentElement).querySelectorAll("*")).find((el) => !el.children.length && !el.closest("span[title]") && /^(archived|archivados?)$/i.test(el.textContent.trim()));
    let archived = "none", open = null;
    if (leaf && row && !drawer()) {
      press(leaf.closest('button, [role=button], [role=listitem], [role=row]') || leaf);
      archived = await until(() => drawer(), 3000) ? "open" : "did not open";
      open = drawer();
      if (open) { await sleep(800); collect(); }
    }

    const SVG = "http://www.w3.org/2000/svg";
    const GREY = "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='1' height='1'%3E%3Crect width='1' height='1' fill='%23b8bec4'/%3E%3C/svg%3E";
    const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]);
    const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const escAttr = (s) => s.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
    let missingSheets = 0;
    const sheet = async (s) => {
      try { return Array.from(s.cssRules).map((r) => r.cssText).join("\n"); } catch (e) {}
      try { const r = await fetch(s.href); if (r.ok) { return await r.text(); } } catch (e) {}
      missingSheets += 1;
      return "";
    };
    const attr = (el, name, v) => {
      if (/^on/i.test(name) || name === "srcset" || name === "poster") { return null; }
      if (name === "src") { return el.localName === "img" ? (v.startsWith("data:image/svg") ? v : GREY) : null; }
      if (name === "href" || name === "xlink:href") { return v.startsWith("#") ? v : null; }
      if (name === "style") { return digits(v.replace(/url\([^)]*\)/g, "none"), 5); }
      if (name === "data-id") { return v.replace(/\d/g, "9"); }
      if (["title", "aria-label", "alt", "placeholder", "data-pre-plain-text", "aria-description", "aria-placeholder", "value"].includes(name)
          || (name.startsWith("data-") && /\s/.test(v))) { return fakeWords(v); }
      return digits(v, 5);
    };
    const walk = async (n) => {
      if (n.nodeType === 3) { return esc(fakeText(n.data)); }
      if (n.nodeType !== 1) { return ""; }
      const tag = n.localName;
      if (["script", "noscript", "iframe", "object", "embed", "template", "audio", "source"].includes(tag)) { return ""; }
      if (tag === "style" || tag === "link") {
        return n.sheet && (tag === "style" || /stylesheet/i.test(n.rel)) ? "<style>" + (await sheet(n.sheet)).replace(/<\/style/gi, "<\\/style") + "</style>" : "";
      }
      if (tag === "meta" && !n.hasAttribute("charset")) { return ""; }
      let out = "<" + tag;
      for (const a of Array.from(n.attributes)) {
        const v = attr(n, a.name, a.value);
        if (v !== null) { out += " " + a.name + '="' + escAttr(v) + '"'; }
      }
      if (n === open) { out += " data-cs-snap-drawer"; }
      out += ">";
      if (VOID.has(tag) && n.namespaceURI !== SVG) { return out; }
      for (const c of Array.from(n.childNodes)) { out += await walk(c); }
      return out + "</" + tag + ">";
    };
    let html = "<!DOCTYPE html>" + await walk(document.documentElement);
    for (const s of document.adoptedStyleSheets || []) { const text = await sheet(s); html = html.replace("</head>", () => "<style>" + text + "</style></head>"); }

    if (open) {
      const back = open.querySelector('[data-icon*="back"], [aria-label="Back"], [aria-label="Atrás"]');
      if (back) { press(back.closest("button, [role=button]") || back); }
      if (!await until(() => !drawer(), 2000)) {
        document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", code: "Escape", keyCode: 27, which: 27, bubbles: true, cancelable: true }));
        await until(() => !drawer(), 1500);
      }
      if (drawer()) { archived = "left open"; }
    }

    // The check before anything leaves the Mac: no name or message from the page, no long number, outside WhatsApp's styles.
    const marks = html.replace(/<style>[\s\S]*?<\/style>/g, "");
    const left = [...secrets].filter((s) => marks.includes(s) || marks.includes(esc(s)) || marks.includes(escAttr(s))).length;
    if (left || /\d{5,}/.test(marks)) {
      return fail("invalid", "the made-up copy still held " + (left ? left + " name or message" + (left === 1 ? "" : "s") : "a long number") + " from the page. Nothing was saved.");
    }
    return { html, bytes: html.length, chatOpen: !!main, archived, missingSheets, checked: secrets.size };
    """#
}
