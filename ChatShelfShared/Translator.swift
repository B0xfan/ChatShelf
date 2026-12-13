import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI
import Translation
import WebKit

/// Translate under the other person's messages that aren't in the device's language (John, 2026-12-13).
/// Done on the device by Apple's translator (iPhone software 18, macOS 15 or newer): no chat text leaves it, and none is logged.
@MainActor
final class Translator: NSObject, ObservableObject, WKScriptMessageHandler {
    /// The device's own language: messages in it get no button.
    static let target = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")

    private struct Job { weak var page: WKWebView?; let id: String; let text: String; let source: Locale.Language; var said: String? }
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
        // Voice notes need Apple's newer speech to text: older systems get no button rather than one that only fails.
        if #available(iOS 26, macOS 26, *) { scripts.addUserScript(WKUserScript(source: "window.chatShelfVoice = true", injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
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
        case "voice":
            guard let id = body["id"] as? String else { return }
            guard let audio = body["audio"] as? String, let sound = Data(base64Encoded: audio) else { return reply(page, id: id, error: "Couldn't turn this voice note into text.") }
            // The page names the file type: only known ones become the file's ending.
            let kind = body["kind"] as? String ?? ""
            transcribe(sound, kind: ["m4a", "mp3", "ogg"].contains(kind) ? kind : "wav", id: id, on: page)
        default: break
        }
    }

    private static func json(_ value: Any) -> String? {
        (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func name(of code: String) -> String { Locale.current.localizedString(forLanguageCode: code) ?? code }

    /// A tap on Translate: queued, then run by the translation task on the screen.
    /// `said` is a voice note's Spanish words, handed back with their translation.
    func translate(_ text: String, id: String, from code: String, on page: WKWebView, said: String? = nil) {
        guard #available(iOS 18, macOS 15, *) else { return reply(page, id: id, said: said, error: "Translate needs iPhone software 18 or macOS 15 or newer.") }
        let source = Locale.Language(identifier: code)
        jobs.append(Job(page: page, id: id, text: text, source: source, said: said))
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
                reply(job.page, id: job.id, text: answer.targetText, from: Self.name(of: job.source.minimalIdentifier), said: job.said)
            } catch {
                // The person said no to the language download, or it is not offered: the message stays as it was.
                reply(job.page, id: job.id, said: job.said, error: "Couldn't translate this message.")
            }
        }
        // Jobs in another language that came in meanwhile get their own session.
        if let next = jobs.first { configuration = TranslationSession.Configuration(source: next.source) }
    }

    private func reply(_ page: WKWebView?, id: String, text: String? = nil, from: String? = nil, said: String? = nil, error: String? = nil) {
        let answer: [String: String?] = ["id": id, "text": text, "from": from, "said": said, "error": error]
        // A page whose account was removed meanwhile is gone: nothing to answer.
        guard let page, let json = Self.json(answer.compactMapValues { $0 }) else { return }
        page.evaluateJavaScript("window.chatShelfTranslated && chatShelfTranslated(\(json))")
    }

    /// A voice note's sound, caught by the page as WhatsApp played it: turned into Spanish text on the device
    /// (John, 2026-12-13: his voice notes are Spanish), then translated like a written message.
    func transcribe(_ sound: Data, kind: String, id: String, on page: WKWebView) {
        guard #available(iOS 26, macOS 26, *) else { return reply(page, id: id, error: "Voice notes need iPhone software 26 or macOS 26 or newer.") }
        Task { [weak page] in
            do {
                let said = try await Self.words(in: sound, kind: kind)
                guard let page else { return }
                if said.isEmpty { return reply(page, id: id, error: "No words heard in this voice note.") }
                // A device set to Spanish needs only the words.
                if Self.target.languageCode == "es" { return reply(page, id: id, said: said) }
                translate(said, id: id, from: "es", on: page, said: said)
            } catch {
                reply(page, id: id, error: "Couldn't turn this voice note into text.")
            }
        }
    }

    /// Apple's on-device speech to text: the sound never leaves the device. The first time, it downloads Spanish.
    /// shortcut: Spanish only, as John asked; a voice note in another language comes out as garbled Spanish.
    @available(iOS 26, macOS 26, *)
    nonisolated private static func words(in sound: Data, kind: String) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(kind)
        try sound.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let spanish = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "es-CR")) else { throw CocoaError(.featureUnsupported) }
        let transcriber = SpeechTranscriber(locale: spanish, preset: .transcription)
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await download.downloadAndInstall() }
        let audio = try AVAudioFile(forReading: file)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let words = Task { try await transcriber.results.reduce("") { $0 + String($1.text.characters) } }
        do {
            if let end = try await analyzer.analyzeSequence(from: audio) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            // Ended, so the words task stops waiting.
            await analyzer.cancelAndFinishNow()
            words.cancel()
            throw error
        }
        return try await words.value.trimmingCharacters(in: .whitespacesAndNewlines)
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
        .cs-vn-box { flex: 0 0 100%; width: 100%; box-sizing: border-box; }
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
      // Voice notes: Chat Shelf presses WhatsApp's play button and catches the sound as it starts, muted and stopped at once,
      // whether WhatsApp plays it through an audio element or through Web Audio. Only while catching; other playing is untouched.
      let catcher = null;
      const rate = 16000;
      // The sound as 16 kHz mono WAV, which Apple's speech to text reads: the page's own decoder, so anything WhatsApp plays works.
      const wav = async (sound) => {
        // shortcut: at most 10 minutes (about 19 MB handed over at once); a longer note needs sending in parts.
        if (sound.duration > 600) throw new Error('too long');
        let r = rate; try { new OfflineAudioContext(1, 1, r); } catch (e) { r = sound.sampleRate; }
        const n = Math.ceil(sound.duration * r), mix = new OfflineAudioContext(1, n, r), source = mix.createBufferSource();
        source.buffer = sound; source.connect(mix.destination); source.start();
        const pcm = (await mix.startRendering()).getChannelData(0), out = new DataView(new ArrayBuffer(44 + n * 2));
        const tag = (at, t) => { for (let i = 0; i < 4; i++) out.setUint8(at + i, t.charCodeAt(i)); };
        tag(0, 'RIFF'); out.setUint32(4, 36 + n * 2, true); tag(8, 'WAVE'); tag(12, 'fmt '); out.setUint32(16, 16, true);
        out.setUint16(20, 1, true); out.setUint16(22, 1, true); out.setUint32(24, r, true); out.setUint32(28, r * 2, true);
        out.setUint16(32, 2, true); out.setUint16(34, 16, true); tag(36, 'data'); out.setUint32(40, n * 2, true);
        for (let i = 0; i < n; i++) out.setInt16(44 + i * 2, Math.max(-1, Math.min(1, pcm[i])) * 0x7fff, true);
        return out.buffer;
      };
      const base64 = (buffer) => {
        const bytes = new Uint8Array(buffer); let s = '';
        for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
        return btoa(s);
      };
      // Sound files the page makes into addresses, kept until it lets them go: read straight from here, as the page's
      // security rules may not allow fetching them.
      const sounds = new Map(), made = URL.createObjectURL, freed = URL.revokeObjectURL;
      URL.createObjectURL = function (o) {
        const url = made.apply(this, arguments);
        if (o instanceof Blob && /^audio\/|^$/.test(o.type)) sounds.set(url, o);
        if (sounds.size > 20) sounds.delete(sounds.keys().next().value);   // ones never let go don't pile up
        return url;
      };
      URL.revokeObjectURL = function (url) { sounds.delete(url); return freed.apply(this, arguments); };
      const play = HTMLMediaElement.prototype.play;
      HTMLMediaElement.prototype.play = function () {
        // Only a sound file the page made itself (a downloaded note), not an alert sound played from WhatsApp's server.
        if (!catcher || this.tagName !== 'AUDIO' || !(this.src || this.currentSrc || '').startsWith('blob:')) return play.apply(this, arguments);
        const caught = catcher; catcher = null;
        const was = this.muted; this.muted = true;
        const started = play.apply(this, arguments);
        let stopped = false;
        const stop = () => { if (stopped) return; stopped = true; this.pause(); this.currentTime = 0; this.muted = was; };
        // Stopped once playing starts, or after a second at most: a page not on screen may never start it.
        Promise.resolve(started).then(stop, stop); setTimeout(stop, 1000);
        const url = this.src || this.currentSrc;
        (sounds.has(url) ? Promise.resolve(sounds.get(url)) : fetch(url).then((r) => r.blob())).then(async (blob) => {
          const bytes = await blob.arrayBuffer();
          // Decoded here when the page can, else the file itself, for Apple's own reader.
          try { caught.resolve({ audio: await wav(await new OfflineAudioContext(1, 1, 44100).decodeAudioData(bytes.slice(0))), kind: 'wav' }); }
          catch (e) { if (e.message === 'too long') return caught.reject(e); caught.resolve({ audio: bytes, kind: /mp4|m4a|aac/.test(blob.type) ? 'm4a' : /mpeg/.test(blob.type) ? 'mp3' : 'ogg' }); }
        }).catch(caught.reject);
        return started;
      };
      const start = AudioBufferSourceNode.prototype.start;
      AudioBufferSourceNode.prototype.start = function () {
        if (!catcher || !this.buffer || this.buffer.duration < 1) return start.apply(this, arguments);   // shorter: an alert sound
        const caught = catcher; catcher = null;
        wav(this.buffer).then((audio) => caught.resolve({ audio, kind: 'wav' }), caught.reject);
        // Started unheard and stopped at once: WhatsApp's player gets its ended event and may stop it again safely.
        this.disconnect(); start.apply(this, arguments); this.stop();
      };
      const listen = (anchor, row) => new Promise((resolve, reject) => {
        // The note's own play button: inside its player first, so a quoted video's play icon above it isn't pressed.
        const isPlay = (x) => /(^|-)play(-|$)/i.test(x.tagName.toLowerCase() === 'title' ? x.textContent || '' : x.getAttribute('data-icon') || '');
        const button = [...anchor.querySelectorAll('[data-icon], svg title')].find(isPlay) || [...row.querySelectorAll('[data-icon], svg title')].reverse().find(isPlay);
        // One at a time: a second note's catch would take the first note's sound.
        if (!button || catcher) return reject(new Error(catcher ? 'busy' : 'no play button'));
        const ticket = catcher = { resolve, reject };
        setTimeout(() => { if (catcher === ticket) { catcher = null; reject(new Error('nothing played')); } }, 20000);
        (button.closest('button, [role=button]') || button.parentElement).click();
      });
      // A voice note's box: its words in Spanish and their translation, one at a time.
      const drawVoice = (anchor, row, id) => {
        const k = known.get(id);
        if (!k) return;
        let box = anchor.nextElementSibling && anchor.nextElementSibling.classList.contains('cs-tr-box') ? anchor.nextElementSibling : null;
        if (!box) { box = document.createElement('div'); box.className = 'cs-tr-box cs-vn-box'; anchor.after(box); }
        const words = k.said ? (k.on && k.text ? k.text : k.said) : '';
        const note = k.said && k.on && k.text ? 'Translated from a Spanish voice note' : k.error || (k.said ? 'Spanish, as heard' : '');
        // Toggle once there is a translation; try again after a failure before any words; none when only the words came back.
        const label = k.busy ? 'Listening…' : k.said ? (k.text ? (k.on ? 'Show Spanish' : 'Show translation') : '') : k.error ? 'Try again' : 'Transcribe and translate';
        const html = (words ? '<span class="cs-tr" dir="auto"></span>' : '') + (note ? '<span class="cs-tr-note"></span>' : '')
          + (label ? `<button type="button" class="cs-tr-btn cs-vn"${k.busy ? ' disabled' : ''}>${icon}<span>${label}</span></button>` : '');
        if (drawn.get(box) === html + words + note) return;
        drawn.set(box, html + words + note);
        box.innerHTML = html;
        if (words) box.querySelector('.cs-tr').textContent = words;
        if (note) box.querySelector('.cs-tr-note').textContent = note;
        const button = box.querySelector('button');
        if (!button) return;
        button.setAttribute('aria-label', k.said ? label : 'Transcribe and translate voice message');
        button.addEventListener('click', (e) => {
          e.preventDefault(); e.stopPropagation();
          if (k.said) { k.on = !k.on; drawVoice(anchor, row, id); return; }
          k.busy = true; k.error = ''; drawVoice(anchor, row, id);
          const attempt = k.attempt = (k.attempt || 0) + 1;
          listen(anchor, row).then((caught) => {
            box.setAttribute('data-cs-heard', '');   // the sound was caught (read by the self-check; no words on the page)
            send({ type: 'voice', id, audio: base64(caught.audio), kind: caught.kind });
            // No answer in 5 minutes (the first time includes downloading Spanish): free the button to try again.
            setTimeout(() => { if (k.busy && !k.said && k.attempt === attempt) { k.busy = false; k.error = "Couldn't turn this voice note into text."; scan(); } }, 300000);
          }, () => {
            k.busy = false; k.error = "Couldn't play this voice note to listen to it."; scan();
          });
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
        for (const anchor of window.chatShelfVoice ? main.querySelectorAll('[data-testid="ptt_audio_body"]') : []) {
          const row = anchor.closest('[role=row]');
          if (!row) continue;
          let id = anchor.getAttribute('data-cs-tr');
          if (!id) {
            const owner = row.querySelector('[data-id]');
            id = mine(row) ? '-' : owner ? 'v' + owner.getAttribute('data-id') : '';
            if (!id) continue;
            anchor.setAttribute('data-cs-tr', id);
            if (id !== '-' && !known.has(id)) known.set(id, { on: false });
          }
          drawVoice(anchor, row, id);
        }
      };
      // The device's answers: which messages are in another language, then each translation.
      window.chatShelfLanguages = (found) => {
        for (const id in found) { const k = known.get(id); if (k) k.lang = found[id]; }
        scan();
      };
      window.chatShelfTranslated = (a) => {
        const k = known.get(a.id);
        if (!k) return;
        Object.assign(k, { busy: false, text: a.text || '', from: a.from || '', error: a.error || '', on: !!a.text, said: a.said || k.said || '' });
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
