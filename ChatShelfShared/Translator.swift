import NaturalLanguage
import SwiftUI
import Translation
import WebKit

/// Translate under the other person's messages that aren't in the device's language (John, 2026-12-13).
/// Done on the device by Apple's translator (iPhone software 18, macOS 15 or newer): no chat text leaves it, and none is logged.
@MainActor
final class Translator: NSObject, ObservableObject, WKScriptMessageHandler {
    /// The device's own language: messages in it get no button.
    static let target = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")

    private struct Job { weak var page: WKWebView?; let id: String; let text: String; let source: Locale.Language }
    private var jobs: [Job] = []
    /// Held as Any: the configuration type only exists on iOS 18 and later.
    @Published fileprivate var configuration: Any?

    /// Which of the page's messages are in another language, for the page to give those a Translate button.
    /// shortcut: one language per message from Apple's language guesser; very short messages ("ok") get no button.
    static func languages(of items: [[String: String]]) -> [String: String] {
        guard #available(iOS 18, macOS 15, *) else { return [:] }
        var found: [String: String] = [:]
        let guesser = NLLanguageRecognizer()
        for item in items {
            guard let id = item["id"], let text = item["text"], text.count >= 8 else { continue }
            guesser.reset()
            guesser.processString(text)
            guard let (language, sure) = guesser.languageHypotheses(withMaximum: 1).first, sure >= 0.7,
                  language != .undetermined, Locale.Language(identifier: language.rawValue).languageCode != target.languageCode else { continue }
            found[id] = language.rawValue
        }
        return found
    }

    /// Gives an account's page the Translate buttons, and listens to them on a channel of its own.
    func attach(_ page: WKWebView) {
        let scripts = page.configuration.userContentController
        scripts.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        scripts.add(WeakScriptHandler(self), name: "chatShelfTranslate")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let page = message.webView, let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "languages":
            guard let items = body["items"] as? [[String: String]] else { return }
            let found = Self.languages(of: items)
            if !found.isEmpty, let json = Self.json(found) { page.evaluateJavaScript("window.chatShelfLanguages && chatShelfLanguages(\(json))") }
        case "translate":
            guard let id = body["id"] as? String, let text = body["text"] as? String, let code = body["lang"] as? String else { return }
            translate(text, id: id, from: code, on: page)
        default: break
        }
    }

    private static func json(_ value: Any) -> String? {
        (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func name(of code: String) -> String { Locale.current.localizedString(forLanguageCode: code) ?? code }

    /// A tap on Translate: queued, then run by the translation task on the screen.
    func translate(_ text: String, id: String, from code: String, on page: WKWebView) {
        guard #available(iOS 18, macOS 15, *) else { return reply(page, id: id, error: "Translate needs iPhone software 18 or macOS 15 or newer.") }
        let source = Locale.Language(identifier: code)
        jobs.append(Job(page: page, id: id, text: text, source: source))
        // While a translation runs, it picks up this job (same language) or starts this language's session when it ends.
        guard !running else { return }
        if var same = configuration as? TranslationSession.Configuration, same.source == source {
            same.invalidate()   // the same settings again: invalidating is what makes the task run once more
            configuration = same
        } else {
            configuration = TranslationSession.Configuration(source: source)   // no target: the system picks the device language it can translate into (a region like en-CR has no pairing of its own)
        }
    }

    private var running = false

    @available(iOS 18, macOS 15, *)
    fileprivate func run(_ session: TranslationSession) async {
        running = true
        defer { running = false }
        let source = session.sourceLanguage   // the session's own language: the settings may have changed before it started
        while let index = jobs.firstIndex(where: { $0.source.minimalIdentifier == source?.minimalIdentifier }) {
            let job = jobs.remove(at: index)
            do {
                let answer = try await session.translate(job.text)
                reply(job.page, id: job.id, text: answer.targetText, from: Self.name(of: job.source.minimalIdentifier))
            } catch {
                // The person said no to the language download, or it is not offered: the message stays as it was.
                reply(job.page, id: job.id, error: "Couldn't translate this message.")
            }
        }
        // Jobs in another language that came in meanwhile get their own session.
        if let next = jobs.first { configuration = TranslationSession.Configuration(source: next.source) }
    }

    private func reply(_ page: WKWebView?, id: String, text: String? = nil, from: String? = nil, error: String? = nil) {
        let answer: [String: String?] = ["id": id, "text": text, "from": from, "error": error]
        // A page whose account was removed meanwhile is gone: nothing to answer.
        guard let page, let json = Self.json(answer.compactMapValues { $0 }) else { return }
        page.evaluateJavaScript("window.chatShelfTranslated && chatShelfTranslated(\(json))")
    }

    /// Adds a Translate button under each message from the other person in another language. Only taps translate;
    /// WhatsApp's own text is never changed, only hidden while its translation shows below it.
    static let script = #"""
    (() => {
      const send = (m) => { try { window.webkit.messageHandlers.chatShelfTranslate.postMessage(m); } catch (e) {} };
      const style = document.createElement('style');
      style.textContent = `
        [data-cs-tr-on] { display: none !important; }
        .cs-tr { display: block; font-size: 15px; line-height: 20px; padding: 2px 0 4px; white-space: pre-wrap; }
        .cs-tr-note { display: block; font-size: 13px; color: #5e6a70; padding: 0 0 4px; }
        .cs-tr-btn { display: flex; align-items: center; justify-content: center; gap: 6px; width: 100%; min-height: 36px; margin-top: 4px;
          border: 0; border-top: 1px solid rgba(0,0,0,.08); background: transparent; color: #008069; font: 600 15px -apple-system, system-ui, sans-serif; }
        .cs-tr-btn:disabled { color: #5e6a70; }
        @media (prefers-color-scheme: dark) { .cs-tr-note, .cs-tr-btn:disabled { color: #8696a0; } .cs-tr-btn { color: #21c063; border-top-color: rgba(255,255,255,.1); } }
      `;
      const icon = '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 5h9M8.5 3v2M6 5c1 4 4 7 7 8M11 5c-1 4-4 7-7 8M13 21l4-9 4 9M14.5 18h5"/></svg>';
      // Per message (WhatsApp's id): its language, and its translation once made, so they survive WhatsApp redrawing the row.
      const known = new Map();
      // What each box last showed, kept here and not on the page, where an agent's page-structure readout would see the text.
      const drawn = new WeakMap();
      // A row without WhatsApp's id gets one made from its sender line and text, hashed so no text sits on the page.
      const hash = (s) => { let h = 0; for (const c of s) h = (h * 31 + c.codePointAt(0)) | 0; return 'm' + (h >>> 0).toString(36); };
      // The account's own messages, told apart as the Mac's chat reader does: WhatsApp's older "true_" id, else a sent tick.
      const mine = (row) => {
        const owner = row.querySelector('[data-id]'), said = /^(true|false)_/.exec(owner ? owner.getAttribute('data-id') || '' : '');
        if (said) return said[1] === 'true';
        return !!row.querySelector('.message-out') || [...row.querySelectorAll('[data-icon], [aria-label], svg title')].some((x) => {
          const icon = x.tagName.toLowerCase() === 'title' ? x.textContent || '' : x.getAttribute('data-icon') || '';
          return (/check|^(msg|status)-time$|^wds-ic-(read|delivered|sent|pending|msg-time|clock)/.test(icon) && !/box|poll|circle/.test(icon))
            || /^\s*(sent|delivered|read|pending|enviado|entregado|le[ií]do|pendiente)\s*$/i.test(x.getAttribute('aria-label') || '');
        });
      };
      // A reply quotes the earlier message above its own text: the message's own text is the last one.
      const bodyOf = (pre) => { const t = [...pre.querySelectorAll('.selectable-text')].filter(e => !e.parentElement.closest('.selectable-text')); return t[t.length - 1]; };
      const draw = (pre, id) => {
        const k = known.get(id), body = bodyOf(pre);
        if (!k || !k.lang || !body) return;
        let box = pre.nextElementSibling && pre.nextElementSibling.classList.contains('cs-tr-box') ? pre.nextElementSibling : null;
        if (!box) { box = document.createElement('div'); box.className = 'cs-tr-box'; pre.after(box); }
        const showing = k.on && k.text;
        body.toggleAttribute('data-cs-tr-on', !!showing);
        const label = k.busy ? 'Translating…' : showing ? 'Show original' : 'Translate';
        const html = (showing ? `<span class="cs-tr" dir="auto"></span><span class="cs-tr-note"></span>` : k.error ? `<span class="cs-tr-note"></span>` : '')
          + `<button type="button" class="cs-tr-btn"${k.busy ? ' disabled' : ''}>${icon}<span>${label}</span></button>`;
        if (drawn.get(box) === html + k.text + k.error) return;   // unchanged: no page change, no loop
        drawn.set(box, html + k.text + k.error);
        box.innerHTML = html;
        if (showing) { box.querySelector('.cs-tr').textContent = k.text; box.querySelector('.cs-tr-note').textContent = 'Translated from ' + k.from; }
        else if (k.error) box.querySelector('.cs-tr-note').textContent = k.error;
        const button = box.querySelector('button');
        button.setAttribute('aria-label', showing ? 'Show original message' : 'Translate message');
        button.addEventListener('click', (e) => {
          e.preventDefault(); e.stopPropagation();
          if (k.text) { k.on = !k.on; draw(pre, id); return; }
          k.busy = true; k.error = ''; draw(pre, id);
          // The text as it reads now: opened by Read more, or edited, since it was first seen.
          const now = bodyOf(pre), text = now ? (now.innerText || '').trim() : '';
          send({ type: 'translate', id, text: text || k.source, lang: k.lang });
        });
      };
      const scan = () => {
        const main = document.getElementById('main');
        if (!main) return;
        const ask = [];
        for (const row of main.querySelectorAll('[role=row]')) {
          const pre = row.querySelector('[data-pre-plain-text]');
          if (!pre) continue;
          let id = pre.getAttribute('data-cs-tr');
          if (!id) {
            // Checked once per message: '-' marks the account's own, so the page's frequent changes don't recheck every row.
            if (mine(row)) { pre.setAttribute('data-cs-tr', '-'); continue; }
            const body = bodyOf(pre), text = body ? (body.innerText || '').trim() : '';
            if (!text) continue;
            const owner = row.querySelector('[data-id]');
            id = (owner && owner.getAttribute('data-id')) || hash(pre.getAttribute('data-pre-plain-text') + text.slice(0, 80));
            pre.setAttribute('data-cs-tr', id);
            if (!known.has(id)) { known.set(id, { source: text, on: false }); ask.push({ id, text }); }
          }
          draw(pre, id);
        }
        if (ask.length) send({ type: 'languages', items: ask });
      };
      // The device's answers: which messages are in another language, then each translation.
      window.chatShelfLanguages = (found) => {
        for (const id in found) { const k = known.get(id); if (k) k.lang = found[id]; }
        scan();
      };
      window.chatShelfTranslated = (a) => {
        const k = known.get(a.id);
        if (!k) return;
        Object.assign(k, { busy: false, text: a.text || '', from: a.from || '', error: a.error || '', on: !!a.text });
        scan();
      };
      let queued = false;
      new MutationObserver(() => { if (!queued && !document.hidden) { queued = true; setTimeout(() => { queued = false; scan(); }, 300); } })
        .observe(document.body, { childList: true, subtree: true });
      // Changes while the page was hidden were skipped: look again when it shows.
      document.addEventListener('visibilitychange', () => { if (!document.hidden) scan(); });
      document.head.appendChild(style);
    })();
    """#
}

/// Runs the translations the page asks for. Sits behind the page: Apple's translator only works from a SwiftUI view,
/// which is also where it asks to download a language the first time.
struct TranslationRunner: View {
    @ObservedObject var translator: Translator

    var body: some View {
        if #available(iOS 18, macOS 15, *) {
            Color.clear.translationTask(translator.configuration as? TranslationSession.Configuration) { session in
                await translator.run(session)
            }
        }
    }
}
