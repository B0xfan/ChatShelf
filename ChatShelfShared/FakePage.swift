import Foundation

/// A local stand-in for WhatsApp Web, used only by the self-test, screenshots and unit tests.
/// It has no login and talks to no server.
enum FakePage {
    static let baseURL = URL(string: "https://chatshelf-selftest.invalid/")!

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
        </main>
        <div id="fake-chats" style="position: absolute; left: -10000px; top: 0; width: 400px; min-width: 748px; overflow: hidden;">
          <div id="pane-side"></div>
          <div id="main"><header><span dir="auto" title=""></span></header><div class="log"></div>
            <footer><div contenteditable="true" role="textbox"></div><button aria-label="Send"><span data-icon="send"></span></button></footer></div>
        </div>
        <script>
          // Laid out like WhatsApp Web's chat list and open chat, off screen, for the agent self-test.
          var chats = {
            "Ana": { unread: 2, messages: [["Ana", "Hi! Is the board ready?", false], ["Me", "Almost", true], ["Ana", "Great, I can pick it up at 4", false]] },
            "Leo Surf": { unread: 0, messages: [["Leo Surf", "Thanks for the wax", false]] }
          };
          function openChat(name) {
            var main = document.getElementById("main");
            main.querySelector("header span").setAttribute("title", name);
            main.querySelector("header span").textContent = name;
            var render = function (list) {
              main.querySelector(".log").innerHTML = list.map(function (m) {
                return '<div class="' + (m[2] ? "message-out" : "message-in") + '"><div class="copyable-text" data-pre-plain-text="[16:0' +
                  chats[name].messages.indexOf(m) + ', 12/5/2026] ' + m[0] + ': "><span class="selectable-text">' + m[1] + '</span></div></div>';
              }).join("");
            };
            // Like WhatsApp Web: the header and newest message show first, the earlier messages a moment later.
            render(chats[name].messages.slice(-1));
            setTimeout(function () { if (main.querySelector("header span").getAttribute("title") === name) { render(chats[name].messages); } }, 400);
            main.querySelector("footer [contenteditable]").textContent = "";
          }
          // Like WhatsApp Web: Enter (without Shift) sends what is in the box. So does the Enter-like "new paragraph" input.
          function send() {
            var box = document.querySelector("#main footer [contenteditable]"), text = box.innerText.trim();
            if (!text) { return; }
            var name = document.querySelector("#main header span").getAttribute("title");
            if (chats[name]) { chats[name].messages.push(["Me", text, true]); renderRows(); }
            var out = document.createElement("div");
            out.className = "message-out";
            out.innerHTML = '<div class="copyable-text" data-pre-plain-text="[16:09, 12/5/2026] Me: "><span class="selectable-text"></span></div>';
            out.querySelector("span").textContent = text;
            document.querySelector("#main .log").appendChild(out);
            box.textContent = "";
            window.chatShelfTest.sent.push(text);
          }
          var composer = document.querySelector("#main footer [contenteditable]");
          composer.addEventListener("keydown", function (e) { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); send(); } });
          composer.addEventListener("beforeinput", function (e) { if (e.inputType === "insertParagraph") { e.preventDefault(); send(); } });
          document.querySelector("#main footer button").addEventListener("click", send);
          // Like WhatsApp Web: the last message's line, with a sent tick when it is the owner's own.
          function renderRows() {
            document.getElementById("pane-side").innerHTML = Object.keys(chats).filter(function (name) { return chats[name].messages.length; }).map(function (name) {
              var c = chats[name], m = c.messages[c.messages.length - 1];
              return '<div role="listitem"><div tabindex="-1"><div class="cell"><span dir="auto" title="' + name + '">' + name + '</span>' +
                (m[2] ? '<span data-icon="status-dblcheck"></span>' : '') + '<span title="' + m[1] + '">' + m[1] + '</span>' +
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
              chats["+" + phone] = { unread: 0, messages: [] };
              openChat("+" + phone);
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
              if (document.querySelector("#main header span").getAttribute("title") === name) {
                var line = document.createElement("div");
                line.className = "message-in";
                line.innerHTML = '<div class="copyable-text" data-pre-plain-text="[16:30, 12/5/2026] ' + name + ': "><span class="selectable-text"></span></div>';
                line.querySelector("span").textContent = text;
                document.querySelector("#main .log").appendChild(line);
              }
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
