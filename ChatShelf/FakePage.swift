import Foundation

/// A local stand-in for WhatsApp Web, used only by the self-test, screenshots and unit tests.
/// It has no login and talks to no server.
enum FakePage {
    static let baseURL = URL(string: "https://chatshelf-selftest.invalid/")!

    static func html(name: String, unread: Int) -> String {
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
        <script>
          window.chatShelfTest = {
            setUnread: function (n) { document.title = n > 0 ? "(" + n + ") WhatsApp" : "WhatsApp"; return document.title; },
            notify: function (title, body) { new Notification(title, { body: body }); return true; },
            permission: function () { return Notification.permission; }
          };
        </script>
        </body></html>
        """
    }
}
