import Foundation

/// The small script added to every account's page. It stands in for the web Notification API,
/// so WhatsApp Web's alerts come to Chat Shelf, which decides whether to show them.
enum Bridge {
    static let handlerName = "chatShelf"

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
      try {
        Object.defineProperty(window, "Notification", { value: ShelfNotification, writable: true, configurable: true });
      } catch (e) { window.Notification = ShelfNotification; }
    })();
    """
}
