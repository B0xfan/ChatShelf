import Foundation

/// A local stand-in for WhatsApp Web, used only by the self-test, screenshots and unit tests.
/// It has no login and talks to no server.
enum FakePage {
    static let baseURL = URL(string: "https://chatshelf-selftest.invalid/")!

    /// For the Translate self-check: a voice note from Ana whose play button plays a one-second tone through an audio element,
    /// as WhatsApp Web does (window.csVnAudio), and one of the account's own (with its sent tick), which gets no button.
    static let voiceNotes = #"""
    (() => {
      document.querySelector('#main .log').insertAdjacentHTML('beforeend', `<div role=row id=cs-vn><div data-id=3EB0VN1><div data-testid=ptt_audio_body aria-label="Voice message"><span id=cs-vn-play role=button><svg><title>ic-play-arrow-filled</title></svg></span></div></div></div><div role=row id=cs-vn-mine><div data-id=3EB0VN2><div data-testid=ptt_audio_body aria-label="Voice message"><svg><title>ic-play-arrow-filled</title></svg></div><span aria-label=" Read "><svg><title>wds-ic-read</title></svg></span></div></div>`);
      const n = 8000, v = new DataView(new ArrayBuffer(44 + n * 2)), tag = (at, t) => [...t].forEach((c, i) => v.setUint8(at + i, c.charCodeAt(0)));
      tag(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); tag(8, 'WAVE'); tag(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
      v.setUint32(24, 8000, true); v.setUint32(28, 16000, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true); tag(36, 'data'); v.setUint32(40, n * 2, true);
      for (let i = 0; i < n; i++) v.setInt16(44 + i * 2, Math.sin(i / 3) * 8000, true);
      const a = window.csVnAudio = new Audio();
      document.getElementById('cs-vn-play').addEventListener('click', () => { a.src = URL.createObjectURL(new Blob([v.buffer], { type: 'audio/wav' })); a.play().catch(() => {}); });
      return 0;
    })()
    """#

    /// With `phone` (digits only), the page opens like WhatsApp Web's `send?phone=` address: a new chat with that number,
    /// or WhatsApp's "invalid number" box for a number that starts 5060000 (not on WhatsApp).
    static func html(name: String, unread: Int, phone: String? = nil) -> String {
        let safe = name
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let title = unread > 0 ? "(\(unread)) WhatsApp" : "WhatsApp"
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><title>\(title)</title>
        <style>
          html, body { margin: 0; height: 100%; font: 13px -apple-system, sans-serif; background: #fff; color: #6e6e73; }
          @media (prefers-color-scheme: dark) { html, body { background: #1e1e1e; color: #98989d; } h1 { color: #f5f5f7 !important; } .art { background: #1f3a2c !important; } }
          main { padding-top: 88px; text-align: center; }
          .art { width: 56px; height: 56px; border-radius: 16px; background: #e8f6ee; display: grid; place-items: center; margin: 0 auto 10px; }
          h1 { font-size: 18px; font-weight: 600; color: #1d1d1f; letter-spacing: -0.03em; margin: 0 0 8px; }
        </style></head>
        <body><main>
          <div class="art"><svg width="34" height="34" viewBox="0 0 34 34" aria-hidden="true">
            <rect x="4" y="7" width="26" height="18" rx="6" fill="#1f8a5b"/>
            <circle cx="12" cy="16" r="1.6" fill="#fff"/><circle cx="17" cy="16" r="1.6" fill="#fff"/><circle cx="22" cy="16" r="1.6" fill="#fff"/>
          </svg></div>
          <h1>\(safe) WhatsApp would appear here</h1>
          <p>Test page. Not a real login.</p>
          <input type="file" id="fake-attach" style="position: fixed; left: 0; top: 0; width: 160px; height: 80px; opacity: 0.01" onclick="window.chatShelfTest.fileClicked = true">
        </main>
        <div id="fake-chats" style="position: absolute; left: -10000px; top: 0; width: 400px; min-width: 748px; overflow: hidden;">
          <div id="pane-side"></div>
          <div id="main"><header><span dir="auto" title=""></span></header><div class="log"></div>
            <footer><div contenteditable="true" role="textbox"></div><button aria-label="Send"><span data-icon="send"></span></button></footer></div>
        </div>
        <script>
          // Laid out like WhatsApp Web's chat list and open chat, off screen, for the agent self-test.
          // Each message: [sender, text, John's own, kind]. Kind "photo" or "voice" has no text, as on WhatsApp Web.
          var chats = {
            "Ana": { unread: 2, number: "50688881111", messages: [["Ana", "Hi! Is the board ready?", false],
              ["Me", "Almost. Sign in here: https://playapages.com/me/in?t=0123456789abcdef0123456789abcdef", true],
              ["Ana", "", false, "photo"], ["Ana", "", false, "voice"], ["Ana", "Great, I can pick it up at 4", false, "reply", "Hi! Is the board ready?"]] },
            "Leo Surf": { unread: 0, number: "50688882222", old: true, messages: [["Leo Surf", "Thanks for the wax", false]] }
          };
          // Like WhatsApp Web's live page (2026-12-07): one row per message, a message id with no address in it, the account's own
          // with a hidden "You:" label, a sent tick drawn as an SVG titled "wds-ic-read" and sitting on the right; a voice note
          // with no text. A chat with old: true uses WhatsApp's older ids ("true_<chat>@c.us_<id>" for the account's own).
          function rowHTML(name, m, i) {
            var time = "4:" + ("0" + i).slice(-2) + " PM";
            var body = m[3] === "photo" ? '<img width="240" height="180" alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7">'
              : m[3] === "voice" ? '<div data-testid="ptt_audio_body" aria-label="Voice message"><svg><title>ic-play-arrow-filled</title></svg></div><span>0:19</span>'
              : '<div class="copyable-text" data-pre-plain-text="[' + time + ', 12/5/2026] ' + m[0] + ': ">' +
                (m[3] === "reply" ? '<div role="button"><span>You</span><span class="selectable-text" data-quote="1">' + m[4] + '</span></div>' : "") +
                '<span class="selectable-text"></span></div>';
            var number = chats[name] && chats[name].number || name.replace(/\\D/g, "");
            var id = chats[name] && chats[name].old ? (m[2] ? "true_" : "false_") + (number ? number + "@c.us" : "88001122334455@lid") + "_3EB0" + i
              : "3EB0" + i + "C9A1F2";
            return '<div role="row"><div data-id="' + id + '" style="text-align: ' + (m[2] ? "right" : "left") + '">' +
              '<div style="display: inline-block; max-width: 65%; text-align: left"><span aria-label="' + (m[2] ? "You:" : m[0] + ":") + '"></span>' + body +
              '<span><span>' + time + '</span>' + (m[2] ? '<span aria-label=" Read "><svg><title>wds-ic-read</title></svg></span>' : "") + '</span></div></div></div>';
          }
          function render(name, list) {
            var log = document.querySelector("#main .log");
            log.innerHTML = '<div role="row"><span>TODAY</span></div>' +
              '<div role="row"><div data-id="3EB0NOTE" data-testid="msg-notification-container"><div data-testid="system_message"><svg><title>ic-lock-filled</title></svg></div></div></div>' + list.map(function (m) { return rowHTML(name, m, chats[name].messages.indexOf(m)); }).join("");
            Array.prototype.forEach.call(log.querySelectorAll(".selectable-text:not([data-quote])"), function (span, i) {
              span.textContent = list.filter(function (m) { return !m[3] || m[3] === "reply"; })[i][1];
            });
          }
          function openChat(name) {
            var main = document.getElementById("main");
            main.querySelector("header span").setAttribute("title", name);
            main.querySelector("header span").textContent = name;
            // Like WhatsApp Web: the header and newest message show first, the earlier messages a moment later.
            render(name, chats[name].messages.slice(-1));
            setTimeout(function () { if (main.querySelector("header span").getAttribute("title") === name) { render(name, chats[name].messages); } }, 400);
            main.querySelector("footer [contenteditable]").textContent = "";
          }
          // Like WhatsApp Web: Enter (without Shift) sends what is in the box. So does the Enter-like "new paragraph" input.
          function send() {
            var box = document.querySelector("#main footer [contenteditable]"), text = box.innerText.trim();
            if (!text) { return; }
            var name = document.querySelector("#main header span").getAttribute("title");
            if (chats[name]) { chats[name].messages.push(["Me", text, true]); renderRows(); render(name, chats[name].messages); }
            box.textContent = "";
            window.chatShelfTest.sent.push(text);
          }
          var composer = document.querySelector("#main footer [contenteditable]");
          composer.addEventListener("keydown", function (e) { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); send(); } });
          composer.addEventListener("beforeinput", function (e) { if (e.inputType === "insertParagraph") { e.preventDefault(); send(); } });
          // Like WhatsApp Web (seen 2026-12-14): a line typed starting with "- " turns into a "• " bullet in the box.
          composer.addEventListener("input", function () {
            var walk = document.createTreeWalker(composer, NodeFilter.SHOW_TEXT), node;
            while ((node = walk.nextNode())) {
              var lineStart = !node.previousSibling || node.previousSibling.nodeName === "BR";
              if (lineStart && /^-[ \\u00a0]/.test(node.data)) { node.replaceData(0, 2, "• "); }
            }
          });
          document.querySelector("#main footer button").addEventListener("click", send);
          // Like WhatsApp Web: the last message's line, with a sent tick when it is the owner's own.
          function renderRows() {
            document.getElementById("pane-side").innerHTML = Object.keys(chats).filter(function (name) { return chats[name].messages.length; }).map(function (name) {
              var c = chats[name], m = c.messages[c.messages.length - 1];
              return '<div role="listitem"><div tabindex="-1"><div class="cell"><span dir="auto" title="' + name + '">' + name + '</span>' +
                '<span>4:' + ("0" + (c.messages.length - 1)).slice(-2) + ' PM</span>' + (m[2] ? '<span data-testid="last-msg-status"><svg><title>wds-ic-read</title></svg></span>' : '') +
                  '<span title="' + m[1] + '">' + m[1] + '</span>' +
                (c.unread ? '<span aria-label="' + c.unread + ' unread messages">' + c.unread + '</span>' : '') + '</div></div></div>';
            }).join("");
            // Like WhatsApp Web: the open-chat handler sits on an inner cell, below the row's tabindex wrapper, and reacts to mousedown.
            Array.prototype.forEach.call(document.querySelectorAll("#pane-side .cell"), function (cell) {
              cell.addEventListener("mousedown", function () { openChat(cell.querySelector("span[title]").getAttribute("title")); });
            });
          }
          renderRows();
          // Like WhatsApp Web's send?phone= address: a short "Starting chat" box, then the chat, or the invalid-number box.
          var phone = "\(phone ?? "")";
          if (phone) {
            var starting = document.createElement("div");
            starting.setAttribute("role", "dialog");
            starting.textContent = "Starting chat";
            document.body.appendChild(starting);
            setTimeout(function () {
              if (phone.indexOf("5060000") === 0) {
                starting.innerHTML = "Phone number shared via url is invalid.<button>OK</button>";
                return;
              }
              starting.remove();
              // Like WhatsApp, a number that already has a chat opens that chat. A new number starting 5066155 shows a
              // business name, and like the live page gives no number for it.
              var known = Object.keys(chats).filter(function (n) { return chats[n].number === phone; })[0];
              var named = known || (phone.indexOf("5066155") === 0 ? "Pet Shop" : "+" + phone);
              if (!known) { chats[named] = { unread: 0, number: named === "Pet Shop" ? "" : phone, messages: [] }; }
              openChat(named);
            }, 600);
          }
        </script>
        <script>
          window.chatShelfTest = {
            setUnread: function (n) { document.title = n > 0 ? "(" + n + ") WhatsApp" : "WhatsApp"; return document.title; },
            notify: function (title, body) { new Notification(title, { body: body }); return true; },
            permission: function () { return Notification.permission; },
            draft: function () { return document.querySelector("#main footer [contenteditable]").innerText.replace(/\\n+$/, ""); },
            sent: [],
            // A new message from someone, as if it just arrived.
            incoming: function (name, text) {
              chats[name].messages.push([name, text, false]);
              chats[name].unread += 1;
              renderRows();
              if (document.querySelector("#main header span").getAttribute("title") === name) { render(name, chats[name].messages); }
              return true;
            },
            // The open chat's own messages lose their sent ticks but stay on the right: what a WhatsApp change could look like.
            mislabel: function () {
              Array.prototype.forEach.call(document.querySelectorAll('#main [aria-label=" Read "]'), function (el) { el.remove(); });
              return true;
            },
            // A chat's WhatsApp number changes (its messages' ids), as if the name now led to another person.
            renumber: function (name, digits) {
              chats[name].number = digits;
              if (document.querySelector("#main header span").getAttribute("title") === name) { render(name, chats[name].messages); }
              return true;
            },
            // Swaps the chat list for a stand-in of WhatsApp's QR code, and back.
            signOut: function () { var list = document.getElementById("pane-side"); if (list) { list.id = "pane-side-hidden"; }
              if (!document.querySelector("[data-ref]")) { var code = document.createElement("div"); code.setAttribute("data-ref", "test"); document.body.appendChild(code); }
              return true; },
            signIn: function () { var code = document.querySelector("[data-ref]"); if (code) { code.remove(); }
              var list = document.getElementById("pane-side-hidden"); if (list) { list.id = "pane-side"; } return true; },
            dropped: "", droppedText: ""
          };
          // Takes a file dropped from Finder, as WhatsApp does, and keeps its name and text for the self-test.
          document.addEventListener("dragover", function (e) { e.preventDefault(); e.dataTransfer.dropEffect = "copy"; });
          document.addEventListener("drop", function (e) {
            e.preventDefault();
            var file = e.dataTransfer.files[0];
            if (!file) { return; }
            window.chatShelfTest.dropped = file.name;
            file.text().then(function (text) { window.chatShelfTest.droppedText = text; });
          });
        </script>
        </body></html>
        """
    }
}
