import Foundation

/// The small script added to every account's page. It stands in for the web Notification API,
/// so WhatsApp Web's alerts come to Chat Shelf, which decides whether to show them.
enum Bridge {
    static let handlerName = "chatShelf"
    /// WhatsApp's "link a device" QR code. The agent's chat reader uses the same test.
    static let signedOutSelector = "[data-ref], canvas[aria-label]"

    static let script = """
    (function () {
      if (window.__chatShelfBridge) { return; }
      window.__chatShelfBridge = true;
      function send(message) {
        try { window.webkit.messageHandlers.\(handlerName).postMessage(message); } catch (e) {}
      }
      function ShelfNotification(title, options) {
        options = options || {};
        this.title = String(title || "");
        this.body = options.body ? String(options.body) : "";
        this.tag = options.tag ? String(options.tag) : "";
        this.onclick = null; this.onclose = null; this.onshow = null; this.onerror = null;
        send({ type: "notify", title: this.title, body: this.body, tag: this.tag });
      }
      ShelfNotification.prototype.close = function () {};
      ShelfNotification.prototype.addEventListener = function () {};
      ShelfNotification.prototype.removeEventListener = function () {};
      Object.defineProperty(ShelfNotification, "permission", { get: function () { return "granted"; } });
      ShelfNotification.requestPermission = function (callback) {
        if (typeof callback === "function") { callback("granted"); }
        return Promise.resolve("granted");
      };
      // Which screen shows: the QR code (signed out) or the chat list (signed in). Anything else, such as
      // loading or the code refreshing, says nothing, so the warning never flickers. Checked whenever the page
      // changes, not on a timer, because WebKit slows the timers of accounts in the background.
      var screen = "", continued = false;
      new MutationObserver(function () {
        // Signed in, the chat list stays put: one quick lookup by id, so WhatsApp's busy page isn't slowed.
        if (screen === "in" && document.getElementById("pane-side")) { return; }
        var now = document.getElementById("pane-side") ? "in" : (document.querySelector('\(signedOutSelector)') ? "out" : "");
        if (now && now !== screen) { screen = now; send({ type: "signin", signedIn: now === "in" }); }
        // On iPhone, WhatsApp can open on its "Download WhatsApp" page instead of the sign-in page: skip it.
        // Only before the first sign-in screen (not on a signed-in page missing its list), and once per app run, so it can't loop.
        if (!now && screen !== "in" && !continued) {
          var skip = Array.prototype.find.call(document.querySelectorAll("a, button, [role=button]"), function (b) {
            return /^\\s*continu\\S*\\s+(to|a|para(\\s+o)?)\\s+whatsapp\\s+web\\s*$/i.test(b.textContent);
          });
          if (skip) {
            continued = true;
            try { if (sessionStorage.chatShelfSkipped) { return; } sessionStorage.chatShelfSkipped = "1"; } catch (e) {}
            skip.click();
          }
        }
      }).observe(document, { childList: true, subtree: true });
      // WhatsApp's message menu could open past the bottom of the window, so Delete couldn't be reached (John, Mac):
      // a menu that runs off the bottom is moved up into the window. Menus hold li items; the message list (also role=application) holds rows.
      // On iPhone, WhatsApp's notices (such as the one after deleting a message) opened half off the right edge (John): a notice
      // too wide for the screen is narrowed, and one that runs off a side is moved back on.
      function fitPopups() {
        // Not while Chat Shelf's iPhone screens slide: everything on them is moving and partly off screen.
        if (document.querySelector("[data-cs-leave]")) { return; }
        document.querySelectorAll("[role=application]:has(li):not(:has([role=row])), [role=menu], [role=dialog], [data-animate-modal-popup]").forEach(function (m) {
          m.style.translate = "";
          if (m.dataset.csNarrowed) { m.style.maxWidth = m.style.minWidth = ""; delete m.dataset.csNarrowed; }
          var r = m.getBoundingClientRect();
          // Nothing hidden, and nothing parked fully off screen (a closed drawer) is pulled into view.
          if (!r.height || r.right <= 0 || r.left >= innerWidth) { return; }
          // Only what sticks out is touched, so a full-window screen (a photo viewer) stays as it is.
          var out = r.left < -1 || r.right > innerWidth + 1, left = 0;
          if (out && r.width > innerWidth - 16) {
            m.style.maxWidth = innerWidth - 16 + "px"; m.style.minWidth = "0"; m.dataset.csNarrowed = "1"; r = m.getBoundingClientRect();
          }
          if (out) { left = r.width >= innerWidth - 16 ? r.left - 8 : r.right > innerWidth - 8 ? r.right - (innerWidth - 8) : (r.left < 8 ? r.left - 8 : 0); }
          var up = Math.min(r.bottom - (innerHeight - 8), r.top - 8);
          if (up > 0 || left) { m.style.translate = -left + "px " + -Math.max(up, 0) + "px"; }
        });
      }
      ["click", "contextmenu"].forEach(function (type) {
        // 800: the notice after a delete comes once WhatsApp has done the delete, after its menu closes.
        document.addEventListener(type, function () { [80, 300, 800].forEach(function (ms) { setTimeout(fitPopups, ms); }); }, true);
      });
      try {
        Object.defineProperty(window, "Notification", { value: ShelfNotification, writable: true, configurable: true });
      } catch (e) { window.Notification = ShelfNotification; }
    })();
    """
}
