import WebKit

/// A copy of an account's WhatsApp page, as it is laid out now, with every name, message, number and photo replaced by
/// made-up text or a grey box. The cloud checks of the iPhone layout load it, so they see WhatsApp's real page structure
/// and styles instead of only FakePage. WhatsApp's own scripts are left out: the copy is a still picture of the page.
/// The copy goes into the public project, so it is refused (invalid) if any text read from the page, or any number of five
/// digits or more, is still in it.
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
      "whatsapp", "message yourself", "business tools", "catalog", "labels", "get the app", "end-to-end encrypted", "unread messages", "unread message"]);
    // In labels and titles, common words of WhatsApp's buttons stay too ("3 unread messages", "Voice call", "Open chat details").
    const words = new Set([...labels].flatMap((l) => l.split(" ")).concat(["call", "video", "voice", "chat", "details", "open", "new", "missed",
      "ended", "emoji", "emojis", "gifs", "stickers", "camera", "contact", "poll", "event", "mute", "pin", "delete", "mark", "as", "and", "or", "the",
      "a", "an", "of", "to", "with", "for", "in", "on", "is", "info", "more", "options", "button", "message", "messages", "list", "filter", "reply",
      "true", "false", "none", "auto",
      // The Spanish words of the same buttons, which the iPhone layout also looks for ("Nuevo chat", "Llamada de voz").
      "nuevo", "nueva", "llamada", "llamadas", "videollamada", "voz", "opciones", "menú", "atrás", "volver", "cerrar", "adjuntar", "enviar",
      "mensaje", "mensajes", "perfil", "ajustes", "comunidades", "canales", "silenciar", "fijar", "eliminar"]));
    const lorem = "lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua".split(" ");
    const fakeWord = (w) => {
      let s = "";
      for (let i = 0; s.length < w.length; i++) { s += lorem[(w.length * 7 + i * 3) % lorem.length]; }
      s = s.slice(0, w.length);
      return w[0] === w[0].toUpperCase() && w[0] !== w[0].toLowerCase() ? s[0].toUpperCase() + s.slice(1) : s;
    };
    // Every digit in words becomes 9, in any script and however it is grouped: times, counts, dates and phone numbers alike.
    const digits = (s) => s.replace(/\p{N}/gu, "9");
    // Sizes, positions and icon shapes need their numbers; no layout number is five digits long.
    // Colour codes such as #008069 stay, only where a colour goes.
    const long = (s, colours) => s.replace(/#[0-9a-f]{3,8}\b|\p{Nd}{5,}/giu, (d) => colours && d[0] === "#" ? d : d.replace(/\p{Nd}/gu, "9"));
    const fakeText = (s) => labels.has(s.trim().toLowerCase()) ? s : digits(s).replace(/\p{L}+/gu, fakeWord);
    const fakeWords = (s) => labels.has(s.trim().toLowerCase()) ? s : digits(s).replace(/\p{L}+/gu, (w) => words.has(w.toLowerCase()) ? w : fakeWord(w));

    // What must not be in the copy: every text and wording the copy is made from, as it was on the page.
    // Text made only of WhatsApp's own words ("Missed voice call") says nothing about anyone and stays.
    const codeNames = new Set();   // WhatsApp's own names for its icons and parts (data-icon, data-testid), kept in the copy
    const secrets = new Map();   // text -> where on the page it was read (text, or the wording's name)
    const add = (s, from = "text") => { s = (s || "").trim(); if ((s.length >= 6 || (s.length >= 4 && s.includes(" "))) && fakeWords(s) !== s && !secrets.has(s)) { secrets.set(s, from); } };

    // The row holding the chat list and the open chat side by side, found as the iPhone layout finds it, and the box WhatsApp
    // opens Archived in: the one before the list's that holds something.
    // With the same guards: at a narrow width, or with something over the right half, there is no row.
    const main = document.getElementById("main");
    const right = main || (innerWidth >= 700 ? document.elementFromPoint(innerWidth * 0.8, innerHeight / 2) : null);
    let row = null;
    if (right && !right.contains(side) && !side.contains(right)) {
      row = side.parentElement;
      while (row && !row.contains(right)) { row = row.parentElement; }
      if (row === document.body || row === document.documentElement) { row = null; }
    }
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

    // Archived is opened for the copy and closed again, as WhatsApp's own back arrow does. Not a chat whose last message reads "Archived" (titled).
    const leaf = Array.from((row ? paneOf(side) : side.parentElement).querySelectorAll("*")).find((el) => !el.children.length && !el.closest("span[title]") && /^(archived|archivados?)$/i.test(el.textContent.trim()));
    let archived = row ? "none" : "no columns found", open = drawer(), opened = false;
    if (open) { archived = "already open"; }   // marked for the copy, and left open as John had it
    else if (leaf && row) {
      press(leaf.closest('button, [role=button], [role=listitem], [role=row]') || leaf);
      archived = await until(() => drawer(), 3000) ? "open" : "did not open";
      open = drawer();
      opened = !!open;
      if (open) { await sleep(800); }
    }

    const SVG = "http://www.w3.org/2000/svg";
    const GREY = "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='1' height='1'%3E%3Crect width='1' height='1' fill='%23b8bec4'/%3E%3C/svg%3E";
    const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]);
    const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const escAttr = (s) => s.replace(/&/g, "&amp;").replace(/"/g, "&quot;");
    let missingSheets = 0, sheets = 0;
    const sheet = async (s) => {
      let text = "";
      try { text = Array.from(s.cssRules).map((r) => r.cssText).join("\n"); } catch (e) {
        try { const r = await fetch(s.href); if (r.ok) { text = await r.text(); } } catch (e) {}
        if (!text) { missingSheets += 1; }
      }
      if (text) { sheets += 1; }
      return text;
    };
    // Kept but for long numbers, and left out of the last check: sizes, positions, icon shapes and WhatsApp's style classes.
    const LAYOUT = new Set(["class", "style", "src", "d", "viewBox", "points", "transform", "width", "height", "x", "y", "x1", "x2", "y1", "y2",
      "cx", "cy", "r", "rx", "ry", "stroke-width", "opacity", "fill-opacity", "stroke-opacity", "stop-opacity", "offset", "tabindex",
      "aria-rowindex", "aria-colindex", "aria-rowcount", "aria-colcount", "aria-level", "aria-setsize", "aria-posinset", "colspan", "rowspan"]);
    // Kept but for long numbers: the names WhatsApp's page and styles find things by.
    const NAMES = new Set(["id", "role", "type", "dir", "lang", "name", "rel", "charset", "xmlns", "version", "data-icon", "data-testid", "data-tab",
      "contenteditable", "spellcheck", "draggable", "focusable", "fill", "stroke", "stroke-linecap", "stroke-linejoin", "fill-rule", "clip-rule",
      "clip-path", "mask", "filter", "preserveAspectRatio", "xml:space", "aria-hidden", "aria-selected", "aria-expanded", "aria-checked",
      "aria-disabled", "aria-haspopup", "aria-pressed", "aria-live", "aria-modal", "aria-autocomplete", "aria-multiline", "aria-current",
      "aria-labelledby", "aria-describedby", "aria-controls", "aria-owns", "aria-activedescendant", "aria-errormessage", "aria-details",
      "for", "list", "form", "headers"]);
    // Drawing details of icons, kept like LAYOUT on SVG only. On anything else they are written over, every digit a 9, so the
    // number check can pass over them everywhere.
    const DRAWING = new Set(["stop-color", "gradientUnits", "gradientTransform", "patternUnits", "patternTransform", "clipPathUnits", "maskUnits",
      "stroke-miterlimit", "stroke-dasharray", "stroke-dashoffset", "font-size", "font-weight", "text-anchor", "dominant-baseline", "color", "fx",
      "fy", "fr", "dx", "dy", "stdDeviation", "in", "in2", "result", "mode", "values", "enable-background", "color-interpolation-filters"]);
    const COLOURS = new Set(["fill", "stroke", "stop-color", "color"]);
    const layout = (el, name) => LAYOUT.has(name) || (DRAWING.has(name) && el.namespaceURI === SVG);
    const attr = (el, name, v) => {
      if (/^on/i.test(name) || name === "srcset" || name === "poster") { return null; }
      if (name === "src") { return el.localName === "img" ? (v.startsWith("data:image/svg") ? v : GREY) : null; }
      if (name === "href" || name === "xlink:href") { return v.startsWith("#") ? long(v) : null; }
      if (name === "style") { return long(v.replace(/url\((?:"[^"]*"|'[^']*'|[^)]*)\)/g, "none"), true); }
      // WhatsApp's own test names are lower-case words joined by - or _ ("last-msg-status"); one that carries a chat's name is written over.
      if (name === "data-testid" && !/^[a-z0-9_-]*$/.test(v)) { add(v, name); return fakeWords(v); }
      if (name === "data-icon" || name === "data-testid") { codeNames.add(v); }
      if (layout(el, name) || NAMES.has(name)) { return long(v, COLOURS.has(name)); }
      // Anything else may hold a name, a number or a message, so it is written over, WhatsApp's own words kept.
      add(v, name);
      return fakeWords(v);
    };
    const walk = async (n) => {
      if (n.nodeType === 3) { add(n.data); return esc(fakeText(n.data)); }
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

    if (opened) {
      const back = open.querySelector('[data-icon*="back"], [data-icon*="arrow-left"], [aria-label="Back"], [aria-label="Atrás"], [aria-label="Volver"]');
      if (back) { press(back.closest("button, [role=button]") || back); }
      // Never Escape: in WhatsApp it also closes the chat John has open.
      if (!await until(() => !drawer(), 2000)) { archived = "left open"; }
    }

    // The check before anything leaves the Mac: no text or wording from the page anywhere in the copy, and, outside WhatsApp's
    // styles and layout numbers, no number of five digits or more however it is grouped ("8888-1111", "+506 8888 1111") but 9s.
    // Looked for outside WhatsApp's styles, which come from WhatsApp, not from chats (font names such as "Helvetica" are in them),
    // and not counting a hidden text that is only one of WhatsApp's icon or part names, which the copy keeps on purpose.
    const markup = html.replace(/<style>[\s\S]*?<\/style>/g, "<style></style>");
    const found = [...secrets.keys()].filter((s) => !codeNames.has(s) && (markup.includes(s) || markup.includes(esc(s)) || markup.includes(escAttr(s))));
    const left = found.length;
    // Where a leftover sits (never what it says), so a miss can be fixed without the copy leaving the Mac.
    const where = [...new Set(found.map((s) => ((markup.match(new RegExp(' ([\\w:-]+)="[^"]*' + escAttr(s).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"))) || [])[1] || "page text"))].join(", ");
    // Its shape only, never its words: read from where, how long, how many words, and whether it looks like a code name.
    const blank = (t) => found.flatMap((f) => [escAttr(f), esc(f), f]).sort((x, y) => y.length - x.length).reduce((t, f) => t.split(f).join("\u25AE"), t);
    const blanked = blank(markup);
    const context = (s) => {
      const i = [escAttr(s), esc(s), s].map((v) => markup.indexOf(v)).filter((n) => n >= 0)[0];
      if (i === undefined) { return "?"; }
      const at = blank(markup.slice(0, i)).length;   // the same place in the blanked copy
      // Cut back to whole tags, so no piece of text or value at either edge escapes the blanking below.
      const cut = blanked.slice(Math.max(0, at - 200), at + 80), whole = cut.slice(cut.indexOf("<"), cut.lastIndexOf(">") + 1);
      return whole.replace(/>[^<]*</g, (t) => t.includes("\u25AE") ? ">\u25AE<" : ">\u25AB<")
        .replace(/="[^"]*"/g, (v) => v.includes("\u25AE") ? '="\u25AE"' : '=""').replace(/\p{N}/gu, "9").replace(/\s+/g, " ");
    };
    const shapes = found.map((s) => "from " + secrets.get(s) + ", " + s.length + " letters, " + s.split(/\s+/).length + " words"
      + (/^[a-z0-9_-]+$/.test(s) ? ", code-like" : /^\p{Lu}/u.test(s) ? ", capitalised" : "")
      // Its place in the copy as tag and wording names only: every value and text is blanked, and every form of every leftover
      // is blanked in the whole copy first, so no slice can cut one in half.
      + ", around it: " + context(s)).join("; ");
    const marks = html.replace(/<style>[\s\S]*?<\/style>/g, "").replace(/ ([\w:-]+)="[^"]*"/g, (a, name) => LAYOUT.has(name) || DRAWING.has(name) ? "" : a);
    const number = (marks.match(/\p{Nd}+(?:[\s\p{Pd}\u2212.\/()+]+\p{Nd}+)*/gu) || []).some((m) => { const d = m.replace(/[^\p{Nd}]/gu, ""); return d.length >= 5 && /[^9]/.test(d); });
    if (left || number) {
      return fail("invalid", "the made-up copy still held " + (left ? left + " name or message" + (left === 1 ? "" : "s") : "a number") + " from the page" + (where ? " (in " + where + ")" : "") + ". Nothing was saved." + (shapes ? " Shapes: " + shapes : ""));
    }
    if (!sheets) { return fail("invalid", "none of WhatsApp's styles could be read, so the copy would not look like the page. Nothing was saved."); }
    return { html, bytes: html.length, chatOpen: !!main, archived, missingSheets, checked: secrets.size };
    """#
}
