import UIKit
import WebKit

/// Test runs on the simulator, against the local pretend WhatsApp page only. Never loads WhatsApp or a real login.
///   --selftest          runs the checks, prints each one and quits (exit code 1 on any failure)
///   --shots <screen>    sets up one screen for a screenshot: main, chat, dark, add, signin, settings, hidden, empty
@MainActor
enum PhoneSelfTest {
    static func runIfAsked(_ model: PhoneModel) async {
        guard model.mode == .test else { return }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--selftest") {
            setvbuf(stdout, nil, _IOLBF, 0)   // each line shows at once, so a stalled run still shows the checks before the stall
            let failures = await run(model)
            await model.cleanUpTestRun()
            exit(failures == 0 ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--shots"), arguments.indices.contains(index + 1) {
            await shot(arguments[index + 1], model)
        }
    }

    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool) {
        if !ok { failures += 1 }
        print("SELFTEST \(ok ? "PASS" : "FAIL"): \(name)")
    }

    /// Waits up to 5 seconds for something the page does on its own time.
    private static func eventually(_ test: () -> Bool) async -> Bool {
        for _ in 0..<50 {
            if test() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return test()
    }

    private static func js(_ page: AccountPage?, _ script: String) async {
        _ = try? await page?.webView.evaluateJavaScript(script)
    }

    /// Waits up to 5 seconds for the page's viewport tag to read `content`.
    private static func viewport(_ page: AccountPage?, becomes content: String) async -> Bool {
        for _ in 0..<50 {
            if (try? await page?.webView.evaluateJavaScript("document.querySelector('meta[name=viewport]')?.content")) as? String == content { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    /// Adds an account and waits for its pretend page, then sets its unread count.
    private static func add(_ name: String, _ kind: AccountKind, _ color: AccountColor, _ model: PhoneModel, unread: Int = 0) async -> Account {
        let account = try! model.addAccount(name: name, kind: kind, color: color)
        _ = await eventually { (model.pages[account.id]?.loads ?? 0) > 0 }
        if unread > 0 { await js(model.pages[account.id], "window.chatShelfTest.setUnread(\(unread))") }
        return account
    }

    static func run(_ model: PhoneModel) async -> Int {
        failures = 0
        // Two accounts, the second with 3 unread on its pretend page.
        let personal = await add("Personal", .personal, .green, model)
        let shop = await add("Playa Pages", .business, .teal, model, unread: 3)

        check("kind's own color is saved as none", model.state.book.account(personal.id)?.color == nil && model.state.book.account(shop.id)?.color == nil)
        check("each account has its own login store", personal.dataStoreID != shop.dataStoreID)
        check("the new account shows", model.selected?.id == shop.id)
        check("unread count read from the page title",
              await eventually { model.unreadCount(shop.id) == 3 })
        await js(model.pages[shop.id], "window.chatShelfTest.setUnread(7)")
        check("unread count follows the page", await eventually { model.unreadCount(shop.id) == 7 })

        // Alerts
        let before = model.notifier.posted.count
        await js(model.pages[shop.id], "window.chatShelfTest.notify('Ana', 'Hi')")
        check("a message alert is posted", await eventually { model.notifier.posted.count == before + 1 })
        check("the page sees permission granted", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("window.chatShelfTest.permission()")) as? String == "granted")
        model.setQuiet(true)
        let held = model.heldBack
        await js(model.pages[shop.id], "window.chatShelfTest.notify('Ana', 'Quiet')")
        check("Quiet holds alerts back", await eventually { model.heldBack == held + 1 } && model.notifier.posted.count == before + 1)
        model.setQuiet(false)
        model.setMuted(shop.id, true)
        await js(model.pages[shop.id], "window.chatShelfTest.notify('Ana', 'Muted')")
        check("a muted account doesn't alert", await eventually { model.heldBack == held + 2 } && model.notifier.posted.count == before + 1)
        model.setMuted(shop.id, false)

        // Signed out and back in
        check("the pretend page reports signed in", await eventually { !model.signedOut.contains(shop.id) })
        let posted = model.notifier.posted.count
        await js(model.pages[shop.id], "window.chatShelfTest.signOut()")
        check("sign-out shows the sign-in help", await eventually { model.signedOut.contains(shop.id) })
        let desk = (try? await model.pages[shop.id]?.webView.evaluateJavaScript("Math.ceil(Math.min(screen.width, screen.height) / 1024 * 1000) / 1000")) as? Double ?? 0
        check("the sign-in page gets computer width, and tapping a box can't zoom it in", await viewport(model.pages[shop.id], becomes: "width=1024, maximum-scale=\(desk)"))
        // The QR code is taken away for this check and put back after (signOut), or signIn() would only rename the list, which the page doesn't notice.
        await js(model.pages[shop.id], "document.querySelectorAll('[data-ref]').forEach(e => e.remove()); document.body.insertAdjacentHTML('beforeend', '<a id=cs-skip onclick=\\'this.dataset.done=1\\'>Continue to WhatsApp Web</a>')")
        check("WhatsApp's Download WhatsApp page is skipped", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("const s = document.getElementById('cs-skip'); s.remove(); chatShelfTest.signOut(); s.dataset.done === '1'")) as? Bool == true)
        check("sign-out sends one notice", model.notifier.posted.count == posted + 1 && model.notifier.posted.last?.kind == .notice)
        model.leaving(background: true)
        check("leaving while signing in keeps the page running a short while", model.keepRunningTask != .invalid)
        model.cameBack()
        check("coming back gives that time back", model.keepRunningTask == .invalid)
        model.chatsHidden = false
        await js(model.pages[shop.id], "window.chatShelfTest.signIn()")
        check("signing in hides the help", await eventually { !model.signedOut.contains(shop.id) })
        check("signed in, the chats get phone width", await viewport(model.pages[shop.id], becomes: AccountPage.phoneViewport(AccountPage.phoneTextScale)))

        // One column, like the WhatsApp app
        // The page is looked up each time, not kept: a page still held here keeps its login store in use.
        func page(_ script: String) async -> Bool { (try? await model.pages[shop.id]?.webView.evaluateJavaScript(script)) as? Bool == true }
        func pageBecomes(_ script: String) async -> Bool {
            for _ in 0..<50 { if await page(script) { return true }; try? await Task.sleep(nanoseconds: 100_000_000) }
            return false
        }
        // WhatsApp's two-column row has a minimum width of 748 (measured on John's phone); the test page copies it.
        // 1 point of slack: at 1.25 times the text size the page width is not a whole number (402 / 1.25 = 321.6).
        // Measured on John's phone before this check: drawn with pageZoom, the page was 440 wide with only 352 on screen.
        let fits = await pageBecomes("innerWidth <= screen.width && document.documentElement.scrollWidth <= innerWidth + 1 && document.querySelector('[data-cs-row]').getBoundingClientRect().width <= innerWidth + 1")
        check("signed in, the page fits the screen", fits)
        if !fits { print("SELFTEST sizes:", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("JSON.stringify([innerWidth, screen.width, document.documentElement.scrollWidth, document.querySelector('[data-cs-row]') && document.querySelector('[data-cs-row]').getBoundingClientRect().width])")) ?? "none") }
        // Measured from John's screenshot: the notice after deleting a message opened with its right half off the screen.
        await js(model.pages[shop.id], "document.body.insertAdjacentHTML('beforeend', '<div id=cs-notice role=dialog style=\\'position:fixed;top:100px;height:150px;width:500px;left:' + (innerWidth - 150) + 'px\\'>Deleted</div>'); document.body.click()")
        check("a notice running off the side of the screen is narrowed and moved onto it",
              await pageBecomes("(() => { const r = document.getElementById('cs-notice').getBoundingClientRect(); return r.left >= 7 && r.right <= innerWidth - 7 })()"))
        await js(model.pages[shop.id], "document.getElementById('cs-notice').remove()")
        check("signed in, the text is drawn bigger", await pageBecomes("Math.abs(visualViewport.scale - \(AccountPage.phoneTextScale)) < 0.01"))
        check("signed in, iPhone's own font", await pageBecomes("getComputedStyle(document.querySelector('#pane-side [role=listitem] span[title]')).fontFamily.includes('system')"))
        check("chat names are bold", await pageBecomes("getComputedStyle(document.querySelector('#pane-side [role=listitem] span[title]')).fontWeight === '600'"))
        check("signed in, the page shows only the chat list",
              await page("document.documentElement.classList.contains('cs-one') && document.getElementById('pane-side').hasAttribute('data-cs-pane') && document.getElementById('main').hasAttribute('data-cs-off') && document.getElementById('main').getBoundingClientRect().height > 0 && !document.documentElement.classList.contains('cs-search')"))
        // A finger tap, as on the phone: touches only, the page's own code turns it into the click.
        func tap(_ selector: String) async {
            await js(model.pages[shop.id], """
                (() => { const el = document.querySelector("\(selector)"), r = el.getBoundingClientRect();
                  const t = new Touch({ identifier: 1, target: el, clientX: r.left + 4, clientY: r.top + 4 });
                  el.dispatchEvent(new TouchEvent('touchstart', { touches: [t], targetTouches: [t], changedTouches: [t], bubbles: true, cancelable: true }));
                  el.dispatchEvent(new TouchEvent('touchend', { touches: [], targetTouches: [], changedTouches: [t], bubbles: true, cancelable: true })); })()
                """)
        }
        // John could not open Archived, a button at the top of the chat list.
        await js(model.pages[shop.id], "document.getElementById('pane-side').insertAdjacentHTML('afterbegin', '<div role=button id=cs-archived onclick=\\'this.dataset.done=1\\'>Archived</div>')")
        await tap("#cs-archived")
        check("a button in the chat list, like Archived, opens with one tap", await page("(() => { const a = document.getElementById('cs-archived'); const done = !!a && a.dataset.done === '1'; a && a.remove(); return done })()"))
        // Measured on John's phone: Archived opens in a box before the list's in WhatsApp's row, 64 in from the left and 45% wide,
        // and (his 2026-12-08 screenshot) a box deeper inside held its list to half the screen.
        await js(model.pages[shop.id], "document.getElementById('pane-side').insertAdjacentHTML('beforebegin', '<div id=cs-drawer><div style=\\'margin-left:64px;max-width:45%\\'><div style=\\'display:flex\\'><div id=cs-arch-list style=\\'width:40%\\'><div role=listitem>Archived</div></div><div style=\\'width:60%\\'>x</div></div></div></div>')")
        check("a drawer WhatsApp opens over the list, like Archived, shows full screen",
              await pageBecomes("(() => { const d = document.getElementById('cs-drawer'), r = document.getElementById('cs-arch-list').getBoundingClientRect(); return d.hasAttribute('data-cs-pane') && !document.querySelector('[data-cs-leave]') && getComputedStyle(d.firstChild).visibility === 'visible' && r.left < 1 && r.width >= innerWidth - 1 })()"))
        await js(model.pages[shop.id], "document.getElementById('cs-drawer').firstChild.textContent = ''")
        check("closing the drawer brings back the chat list", await pageBecomes("document.getElementById('pane-side').hasAttribute('data-cs-pane') && document.getElementById('cs-drawer').hasAttribute('data-cs-off')"))
        await js(model.pages[shop.id], "document.getElementById('cs-drawer').remove()")
        // In a blank frame of its own, inside a layer shared with an icon button and another notice; looked at just before the first drawing after it is added.
        await js(model.pages[shop.id], "document.body.insertAdjacentHTML('beforeend', '<div id=cs-toasts><div id=cs-frame style=\\'padding:24px\\'><div id=cs-offer><div><span>Get WhatsApp for Mac</span></div><button>Get the app</button></div></div><button></button><div>Chat pinned</div></div>'); requestAnimationFrame(() => { window.csFirst = getComputedStyle(document.getElementById('cs-frame')).display })")
        check("WhatsApp's Get WhatsApp for Mac pop-out and its blank frame are hidden before they are drawn, and never a column, a chat or another notice",
              await pageBecomes("window.csFirst === 'none' && getComputedStyle(document.getElementById('cs-toasts')).display !== 'none' && !document.querySelector('[data-cs-row] > [data-cs-ad], [data-cs-ad] #main, [data-cs-ad] #pane-side, [data-cs-ad] [data-cs-pane]')"))
        // WhatsApp reuses its toast box for other news, which must show: here its text is changed in place.
        await js(model.pages[shop.id], "document.querySelector('#cs-offer span').firstChild.data = 'Chat archived'; document.querySelector('#cs-offer button').firstChild.data = 'Undo'")
        check("the box shows again once it holds something else", await pageBecomes("getComputedStyle(document.getElementById('cs-frame')).display !== 'none' && getComputedStyle(document.getElementById('cs-offer')).display !== 'none'"))
        await js(model.pages[shop.id], "document.getElementById('cs-toasts').remove()")
        // Chat Shelf's title and account bar float over the list: room is left for them in the page's units (points / 1.25).
        let realCover = model.pages[shop.id]?.cover ?? (top: 0, bottom: 0)
        model.pages[shop.id]?.setCover(top: 100, bottom: 72)
        // Compared with the room the page was given, as its scale depends on the text size.
        let room = "(() => { const s = getComputedStyle(document.getElementById('pane-side').closest('[data-cs-list]')), h = getComputedStyle(document.documentElement), near = (a, b) => parseFloat(b) > 0 && Math.abs(parseFloat(a) - parseFloat(b)) < 0.5; return near(s.paddingTop, h.getPropertyValue('--cs-top')) && near(s.paddingBottom, h.getPropertyValue('--cs-bottom')) })()"
        let roomOK = await pageBecomes(room)
        check("the list leaves room under Chat Shelf's title and account bar", roomOK)
        if !roomOK { print("SELFTEST room:", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("(() => { const s = getComputedStyle(document.getElementById('pane-side').closest('[data-cs-list]') || document.body), h = getComputedStyle(document.documentElement); return s.paddingTop + ' ' + s.paddingBottom + ' vars ' + h.getPropertyValue('--cs-top') + ' ' + h.getPropertyValue('--cs-bottom') + ' list ' + !!document.querySelector('[data-cs-list]') })()")) ?? "none") }
        // As on John's phone: WhatsApp's notices layer sits in the row after the screens, 64 in from the left.
        await js(model.pages[shop.id], "document.querySelector('[data-cs-row]').insertAdjacentHTML('beforeend', '<div id=wds-toast-container style=\\'margin-left:64px\\'><div id=cs-note style=\\'height:40px\\'>Chat archived <button>Undo</button></div></div>')")
        // Measured against WhatsApp's row, which fills the screen on the real page.
        let noteOK = await pageBecomes("(() => { const t = document.getElementById('wds-toast-container'), r = document.getElementById('cs-note').getBoundingClientRect(), row = document.querySelector('[data-cs-row]').getBoundingClientRect(); return !t.hasAttribute('data-cs-off') && !t.hasAttribute('data-cs-pane') && getComputedStyle(document.getElementById('cs-note')).visibility === 'visible' && r.left - row.left < 1 && r.height > 0 && Math.abs(r.bottom - (row.bottom - parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--cs-bottom')))) < 1 })()")
        check("WhatsApp's notices, like Chat archived, show above the account bar", noteOK)
        if !noteOK { print("SELFTEST note:", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("(() => { const t = document.getElementById('wds-toast-container'), n = document.getElementById('cs-note'), r = n.getBoundingClientRect(), w = document.querySelector('[data-cs-row]').getBoundingClientRect(), c = getComputedStyle(t); return [...t.attributes].map(a => a.name).join(' ') + ' | note ' + [r.left, r.top, r.bottom, r.height, getComputedStyle(n).visibility] + ' | row ' + [w.top, w.bottom] + ' inner ' + innerHeight + ' | layer ' + [c.position, c.bottom, c.translate, c.display] + ' parent ' + t.parentElement.hasAttribute('data-cs-row') + ' bottom var ' + getComputedStyle(document.documentElement).getPropertyValue('--cs-bottom') })()")) ?? "none") }
        check("a notice leaves the chat list showing", await page("document.getElementById('pane-side').closest('[data-cs-row] > *').hasAttribute('data-cs-pane')"))
        await js(model.pages[shop.id], "document.getElementById('wds-toast-container').remove()")
        let listHeight = model.pages[shop.id]?.webView.bounds.height
        await tap("#pane-side [role=listitem] span[title]")
        // WhatsApp puts the cursor in the message box while the chat is still off to the right; on John's phone that scrolled the chat 64 points left.
        // The cursor is put there in the same moment the slide is seen.
        check("an opened chat slides in over the list, like an iPhone app", await pageBecomes("!!document.getElementById('pane-side').closest('[data-cs-leave=under]') && (document.querySelector('#main footer [contenteditable]').focus(), true)"))
        check("tapping a chat once opens it full screen", await eventually { model.openChats.contains(shop.id) })
        check("a chat leaves no room for Chat Shelf's title", await page("getComputedStyle(document.getElementById('main').closest('[data-cs-pane]')).paddingTop === '0px'"))
        check("the open chat lines up with the screen after the slide", await pageBecomes("!document.querySelector('[data-cs-leave]') && Math.abs(document.getElementById('main').getBoundingClientRect().left - document.querySelector('[data-cs-row]').getBoundingClientRect().left) < 1"))
        check("the open chat replaces the list once the slide ends",
              await pageBecomes("document.getElementById('main').hasAttribute('data-cs-pane') && document.getElementById('pane-side').hasAttribute('data-cs-off') && getComputedStyle(document.getElementById('cs-back')).display === 'flex'"))
        // Measured with the keyboard down: the cursor put in the message box can bring it up, which rightly shrinks the page.
        await js(model.pages[shop.id], "document.activeElement && document.activeElement.blur()")
        let sameSize = await eventually { model.pages[shop.id]?.webView.bounds.height == listHeight }
        check("the page keeps its size as a chat opens, so nothing rides up", sameSize)
        if !sameSize { print("SELFTEST heights: list \(listHeight ?? -1), chat \(model.pages[shop.id]?.webView.bounds.height ?? -1)") }
        // The test page redraws its messages 400 ms after a chat opens, which would wipe the row below.
        try? await Task.sleep(nanoseconds: 700_000_000)
        // A WhatsApp Business top bar, laid out like WhatsApp's: photo and name, then shop, labels, video, call and menu in one group.
        await js(model.pages[shop.id], "{ const h = document.querySelector('#main header'); h.dataset.was = h.innerHTML; h.style.display = 'flex'; h.innerHTML = '<div style=\\'display:flex\\'><div><img></div><div><div><span>Playa Pages client</span></div></div></div><div><div style=\\'display:flex\\'>' + ['catalog', 'labels', 'video-call', 'voice-call', 'menu'].map(i => '<div style=\\'width:40px\\'><span data-icon=' + i + '></span></div>').join('') + '</div></div>' }")
        check("a WhatsApp Business chat shows the name, with only video and call beside it",
              await pageBecomes("(() => { const b = [...document.querySelectorAll('#main header [data-icon]')].filter(i => i.parentElement.getBoundingClientRect().width && getComputedStyle(i.parentElement).opacity !== '0').map(i => i.dataset.icon).join(); return b === 'video-call,voice-call' && document.querySelector('#main header > div:first-child > div:last-child').getBoundingClientRect().width > 100 })()"))
        await js(model.pages[shop.id], "{ const h = document.querySelector('#main header'); h.innerHTML = h.dataset.was; h.style.display = '' }")
        // A GIF row as on John's phone: four boxes down sits the row with computer gutters (62 left, 57 right), then a 336-wide box.
        await js(model.pages[shop.id], "document.querySelector('#main .log').insertAdjacentHTML('beforeend', '<div role=row id=cs-gif><div><div><div><div style=\\'display:flex;padding:0 57px 0 62px\\'><div style=\\'width:336px;max-width:336px\\'><div style=\\'width:330px;height:192px\\'><img src=\\'blob:x\\' style=\\'width:330px;height:192px;display:block\\'></div></div></div></div></div></div></div>')")
        check("a GIF in an open chat fits the screen", await pageBecomes("document.querySelectorAll('#cs-gif *').length > 2 && [...document.querySelectorAll('#cs-gif *')].every(n => n.getBoundingClientRect().right <= innerWidth + 1)"))
        // As on John's phone: the GIF's box grows after the picture was first measured.
        await js(model.pages[shop.id], "document.querySelector('#cs-gif img').parentElement.style.width = '400px'")
        check("a GIF box that grows later still fits", await pageBecomes("document.querySelectorAll('#cs-gif *').length > 2 && [...document.querySelectorAll('#cs-gif *')].every(n => n.getBoundingClientRect().right <= innerWidth + 1)"))
        check("a message is at most three quarters of the screen wide, like the WhatsApp app", await pageBecomes("document.querySelector('#cs-gif > div > div > div > div > div').getBoundingClientRect().width <= innerWidth * 0.77"))
        check("messages use the phone's narrow side gutters", await pageBecomes("parseFloat(getComputedStyle(document.querySelector('#cs-gif > div > div > div > div')).paddingLeft) <= 16"))
        // A GIF arrives as a silent video; like the WhatsApp app it plays by itself and loops.
        await js(model.pages[shop.id], "document.querySelector('#cs-gif img').insertAdjacentHTML('afterend', '<video muted playsinline></video><video id=cs-sound playsinline></video>')")
        check("a GIF plays by itself and loops", await pageBecomes("document.querySelector('#cs-gif video').hasAttribute('data-cs-play') && document.querySelector('#cs-gif video').loop && document.querySelector('#cs-gif video').autoplay"))
        check("a video with sound is not started", await page("!document.getElementById('cs-sound').loop && !document.getElementById('cs-sound').autoplay"))
        await js(model.pages[shop.id], "document.getElementById('cs-gif').remove()")
        if #available(iOS 18, *) {
            // A Spanish message from the other person, and one of the account's own (with its sent tick).
            await js(model.pages[shop.id], "document.querySelector('#main .log').insertAdjacentHTML('beforeend', `<div role=row id=cs-es><div data-id=3EB0ES1><div class=copyable-text data-pre-plain-text=\"[4:30 PM] Ana: \"><span class=selectable-text>¿Puedes traer la tabla mañana por la mañana, por favor?</span></div></div></div><div role=row id=cs-es-mine><div data-id=3EB0ES2><div class=copyable-text data-pre-plain-text=\"[4:31 PM] Me: \"><span class=selectable-text>Sí, claro, la llevo mañana temprano a la tienda.</span></div><span aria-label=\" Read \"><svg><title>wds-ic-read</title></svg></span></div></div>`)")
            check("a message in another language gets a Translate button", await pageBecomes("!!document.querySelector('#cs-es .cs-tr-btn')"))
            check("the account's own messages and English ones get no Translate button",
                  await page("!document.querySelector('#cs-es-mine .cs-tr-btn') && !document.querySelector('#main .log [role=row]:not([id^=cs-es]) .cs-tr-btn:not(.cs-vn)')"))
            await js(model.pages[shop.id], "document.getElementById('cs-es').remove(); document.getElementById('cs-es-mine').remove()")
            await js(model.pages[shop.id], FakePage.voiceNotes)
            check("a voice note from the other person gets Transcribe and translate, the account's own none",
                  await pageBecomes("!!document.querySelector('#cs-vn .cs-vn') && !document.querySelector('#cs-vn-mine .cs-vn')"))
            await js(model.pages[shop.id], "document.querySelector('#cs-vn .cs-vn').click()")
            check("Transcribe and translate catches the voice note's sound, then leaves the player stopped and unmuted",
                  await pageBecomes("document.querySelector('#cs-vn .cs-vn-box').hasAttribute('data-cs-heard') && csVnAudio.paused && !csVnAudio.muted"))
            await js(model.pages[shop.id], "document.getElementById('cs-vn').remove(); document.getElementById('cs-vn-mine').remove()")
        }
        await js(model.pages[shop.id], "document.getElementById('cs-back').click()")
        // The chat is closed in WhatsApp only after it has slid away, so it still shows its messages while leaving.
        check("back slides the chat off the list, still showing it", await pageBecomes("!!document.getElementById('main') && !!document.getElementById('main').closest('[data-cs-leave=over]')"))
        check("back returns to the chat list", await eventually { !model.openChats.contains(shop.id) })
        // Checked again after the moment in which a tap's late reopen could have fired.
        try? await Task.sleep(nanoseconds: 600_000_000)
        let listBack = await page("document.getElementById('pane-side').hasAttribute('data-cs-pane') && !document.documentElement.classList.contains('cs-chat')")
        check("the list shows again", listBack)
        model.pages[shop.id]?.setCover(top: realCover.top, bottom: realCover.bottom)
        // WhatsApp's columns lost (here the list's name taken away): after a second the page shows at computer width, and Chat Shelf's
        // title and bar sit above and below it instead of over it. Found again, they float once more.
        await js(model.pages[shop.id], "document.getElementById('pane-side').id = 'cs-lost'; document.body.appendChild(document.createElement('i'))")
        check("a page that loses WhatsApp's columns keeps Chat Shelf's title and bar off it", await eventually { model.wideLayouts.contains(shop.id) })
        await js(model.pages[shop.id], "document.getElementById('cs-lost').id = 'pane-side'; document.body.appendChild(document.createElement('i'))")
        check("found again, the title and bar float over the list once more", await eventually { !model.wideLayouts.contains(shop.id) })
        if !listBack { print("SELFTEST state:", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("document.documentElement.className + ' | side: ' + [...document.getElementById('pane-side').attributes].map(a => a.name).join(' ')")) ?? "none") }
        check("New chat without WhatsApp's button does nothing", (try? await model.pages[shop.id]?.webView.evaluateJavaScript("chatShelfNewChat()")) as? Bool == false)

        // Hide chats when leaving
        model.leaving(background: false)
        check("chats are covered as soon as the app pauses", model.chatsHidden)
        model.cameBack()
        check("a pause without leaving uncovers them", !model.chatsHidden)
        model.leaving(background: false)
        model.leaving(background: true)
        check("leaving with every account signed in asks for no extra time", model.keepRunningTask == .invalid)
        model.cameBack()
        check("after leaving the app they stay covered", model.chatsHidden)
        model.chatsHidden = false
        model.setHideWhenLeaving(false)
        model.leaving(background: true)
        check("the setting turned off leaves chats showing", !model.chatsHidden)
        model.cameBack()
        model.setHideWhenLeaving(true)

        // Account menu
        model.setZoom(shop.id, TextSize.bigger(1))
        let shopBigger = await viewport(model.pages[shop.id], becomes: AccountPage.phoneViewport(AccountPage.phoneScale(1.15)))
        let personalSame = (try? await model.pages[personal.id]?.webView.evaluateJavaScript("document.querySelector('meta[name=viewport]')?.content")) as? String
        check("text size is per account", shopBigger && personalSame == AccountPage.phoneViewport(AccountPage.phoneTextScale))
        check("big text sizes are capped at twice", AccountPage.phoneScale(3) == 2)
        model.move(shop.id, by: -1)
        check("Move Left", model.accounts.map(\.id) == [shop.id, personal.id])
        model.move(shop.id, by: -1)
        check("Move Left at the start does nothing", model.accounts.map(\.id) == [shop.id, personal.id])
        model.setColor(shop.id, .orange)
        model.setKind(shop.id, to: .personal)
        try? model.rename(shop.id, to: "  Shop  ")
        let saved = model.file.load()
        check("changes are saved", saved.book.account(shop.id)?.color == .orange && saved.book.account(shop.id)?.kind == .personal
              && saved.book.account(shop.id)?.name == "Shop" && saved.book.account(shop.id)?.zoom == 1.15 && saved.hideWhenLeaving)
        check("an empty name is refused", (try? model.rename(shop.id, to: "  ")) == nil)

        // Links
        // Not kept in a variable: a page still held here keeps its login store in use, and Remove can't delete it.
        let outside = await model.pages[shop.id]!.webView(model.pages[shop.id]!.webView, decidePolicyFor: FakeAction(url: URL(string: "https://example.com/")!))
        check("outside links don't open in the page", outside == .cancel)
        check("PhoneTheme initials", PhoneTheme.initials("Playa Pages") == "PP" && PhoneTheme.initials("personal") == "P")

        // Remove
        await model.remove(shop.id)
        check("remove takes the account and its page away", model.state.book.account(shop.id) == nil && model.pages[shop.id] == nil)
        check("remove deletes its login store", model.state.pendingStoreRemovals.isEmpty)
        check("the other account shows", model.selected?.id == personal.id)

        print("SELFTEST DONE: \(failures) failed")
        return failures
    }

    /// Sets up one screen for a screenshot and leaves it showing.
    static func shot(_ screen: String, _ model: PhoneModel) async {
        guard screen != "empty" else { return }
        if screen.hasPrefix("real-") { return await realShot(String(screen.dropFirst(5)), model) }
        let personal = await add("Personal", .personal, .green, model, unread: screen == "dark" ? 1 : 0)
        let shop = await add("Playa Pages", .business, .teal, model, unread: screen == "dark" ? 0 : 3)
        model.select(screen == "dark" || screen == "signin" ? shop.id : personal.id)
        switch screen {
        case "dark":
            model.setAppearance(.dark)
            model.setZoom(shop.id, 1.25)
        case "add":
            model.addPreset = "Playa Pages"
            model.sheet = .add
        case "signin":
            _ = await eventually { !model.signedOut.contains(shop.id) }
            await js(model.pages[shop.id], "window.chatShelfTest.signOut()")
        case "settings":
            model.sheet = .settings
        case "hidden":
            model.chatsHidden = true
        case "chat":
            await js(model.pages[personal.id], "var n = document.querySelector('#pane-side [role=listitem] span[title]'); n.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); n.click()")
            _ = await eventually { model.openChats.contains(personal.id) }
        default:
            break
        }
    }
}

extension PhoneSelfTest {
    /// The made-up copy of WhatsApp's real page (chats snapshot on the Mac), which the cloud check puts in Documents.
    /// list, chat and archived set up that screen; slides goes list, chat, list, Archived, list, prints how smoothly each
    /// slide drew, and quits.
    static func realShot(_ screen: String, _ model: PhoneModel) async {
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("whatsapp-page.html")
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let html = try? String(contentsOf: file, encoding: .utf8) else { print("REALPAGE missing \(file.path)"); exit(1) }
        AccountPage.testHTML = html
        let account: Account
        do { account = try model.addAccount(name: "Personal", kind: .personal, color: .green) } catch { print("REALPAGE no account: \(error)"); exit(1) }
        model.select(account.id)
        func page(_ script: String) async -> Any? { try? await model.pages[account.id]?.webView.evaluateJavaScript(script) }
        // The big copy takes a while to draw; the layout is ready once the two columns are found.
        var columns = false
        for _ in 0..<150 {
            columns = await page("!!document.querySelector('[data-cs-row]')") as? Bool == true
            if columns { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard columns else { print("REALPAGE no columns: the iPhone layout did not find the chat list and chat in the copy"); exit(1) }
        // Stands in for WhatsApp's scripts: the open chat is taken out (the list) or put back (a chat), and Archived's box emptied or filled.
        // WhatsApp's colours follow the phone's look on its own page; the copy keeps the Mac's, so the look is set here.
        _ = await page("""
        (() => {
          const main = document.getElementById('main'), home = main && main.parentElement, next = main && main.nextSibling;
          const drawer = document.querySelector('[data-cs-snap-drawer]'), inside = drawer ? drawer.innerHTML : '';
          document.body.classList.toggle('dark', matchMedia('(prefers-color-scheme: dark)').matches);
          window.csSnap = (screen) => {
            if (drawer) drawer.innerHTML = screen === 'archived' ? inside : '';
            // Leaving a chat is Chat Shelf's Back button, which slides the chat away before WhatsApp closes it.
            const back = document.getElementById('cs-back');
            if (main && screen === 'chat') { if (!main.isConnected) home.insertBefore(main, next && next.parentNode === home ? next : null); }
            else if (main && document.documentElement.classList.contains('cs-chat') && back) { back.click(); setTimeout(() => main.remove(), 700); }
            else if (main) main.remove();
            return true;
          };
          // Each slide's frames: how many, the longest gap between two, and how many gaps were over 25 ms (a dropped frame at 60 a second).
          window.csFrames = (ms) => new Promise((done) => { const gaps = []; let last = performance.now(); const t0 = last;
            const step = (now) => { gaps.push(now - last); last = now; if (now - t0 < ms) requestAnimationFrame(step); else done(JSON.stringify({ frames: gaps.length,
              longest: Math.round(Math.max(...gaps)), slow: gaps.filter((g) => g > 25).length })); }; requestAnimationFrame(step); });
          csSnap('list');
          return true;
        })()
        """)
        let ready = await page("JSON.stringify({ row: !!document.querySelector('[data-cs-row]'), drawer: !!document.querySelector('[data-cs-snap-drawer]'), body: document.body.className })")
        print("REALPAGE ready: \(ready ?? "no answer")")
        guard screen == "slides" else {
            // After Chat Shelf's next look at the page (every 60 ms), so it sees the chat come back as a chat being opened.
            try? await Task.sleep(nanoseconds: 500_000_000)
            if screen != "list" { _ = await page("csSnap('\(screen)')") }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            print("REALPAGE shown: \(screen)")
            return
        }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        for next in ["chat", "list", "archived", "list"] {
            let frames = try? await model.pages[account.id]?.webView.callAsyncJavaScript("csSnap(screen); return await csFrames(600)", arguments: ["screen": next], in: nil, contentWorld: .page)
            print("REALPAGE slide to \(next): \(frames ?? "no answer")")
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        exit(0)
    }
}

private final class FakeAction: WKNavigationAction {
    private let fakeRequest: URLRequest
    init(url: URL) { fakeRequest = URLRequest(url: url); super.init() }
    override var request: URLRequest { fakeRequest }
    override var targetFrame: WKFrameInfo? { nil }
    override var shouldPerformDownload: Bool { false }
}
