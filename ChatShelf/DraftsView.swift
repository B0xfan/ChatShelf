import SwiftUI
import WebKit

/// The Drafts button under the accounts in the sidebar, with the number of drafts waiting. Admin uses it too.
struct DraftsTile: View {
    let count: Int
    let selected: Bool
    var title = "Drafts"
    var symbol = "text.bubble"

    var body: some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Theme.replyBubble)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.personal, lineWidth: selected ? 2 : 0))
                .frame(width: 40, height: 40)
                .overlay(Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.replyText))
                .overlay(alignment: .topTrailing) {
                    if let text = UnreadCount.badgeText(count) {
                        Text(text)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Theme.personal))
                            .overlay(Capsule().strokeBorder(selected ? Theme.tileSelected : Theme.sidebar, lineWidth: 2).padding(-2))
                            .fixedSize()
                            .offset(x: 6, y: -5)
                    }
                }
                .padding(.bottom, 1)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.replyText)
        }
        .padding(.top, 8)
        .padding(.bottom, 7)
        .padding(.horizontal, 6)
        .frame(width: Theme.tileWidth)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Theme.tileSelected)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.tileBorder))
                    .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(count) waiting")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Replies agents drafted, newest first, each with Send, Edit and Discard. Shown in place of the WhatsApp page.
struct DraftsPage: View {
    @ObservedObject var model: ShelfModel
    /// The page underneath, which must not get typing while this covers it.
    let webView: WKWebView
    @State private var showEnglish = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Drafts waiting for you")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                if !model.drafts.isEmpty {
                    Text(model.drafts.count == 1 ? "1 reply. Nothing goes out until you press Send."
                         : "\(model.drafts.count) replies, newest first. Nothing goes out until you press Send.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Toggle("Show English under Spanish", isOn: $showEnglish)
                    .toggleStyle(.checkbox)
                    .fixedSize()
            }
            .padding(.horizontal, 24)
            .frame(height: 52)
            .background(Theme.main)
            Rectangle().fill(Theme.cardBorder).frame(height: 1)
            if model.drafts.isEmpty {
                VStack(spacing: 8) {
                    ChatArt().padding(.bottom, 2)
                    Text("No drafts waiting")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text("When the helper drafts a reply, it waits here until you send it.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.top, 88)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        ForEach(model.drafts) { draft in
                            DraftCard(model: model, draft: draft, account: model.state.book.account(draft.account), showEnglish: showEnglish)
                        }
                        Text("The helper's drafts wait here instead of sitting in WhatsApp's message box. Sent replies drop off this list.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.draftsBackground)
        .onAppear {
            // Typing must not reach the WhatsApp page underneath.
            if let window = webView.window, (window.firstResponder as? NSView)?.isDescendant(of: webView) == true {
                window.makeFirstResponder(nil)
            }
        }
    }
}

/// One draft, laid out as John approved on 2026-12-07 at 20:24 (Workbench artifact "Drafts card redesign"):
/// who it goes to, the helper's doubts and notes, everything they wrote since his last reply, the reply with its links,
/// what the helper did, and Send naming the number.
struct DraftCard: View {
    @ObservedObject var model: ShelfModel
    let draft: Draft
    let account: Account?
    let showEnglish: Bool
    @State private var edited = ""
    @State private var confirming = false

    private var editing: Bool { model.editingDraft == draft.id }
    /// The number the reply goes to, as WhatsApp writes it.
    private var phone: String? { draft.number.map(DraftQueue.phone) }
    /// The business when the helper named it, else the chat's name.
    private var who: String { draft.business ?? draft.chat }
    private var sendTitle: String { (draft.stale ? "Send Anyway" : "Send") + (phone.map { " to \($0)" } ?? "") }

    var body: some View {
        let sending = model.draftsSending.contains(draft.id)
        VStack(alignment: .leading, spacing: 12) {
            header
            if let listing = draft.listing {
                HStack(spacing: 4) {
                    Text("Listing:")
                    if let url = DraftQueue.listingLink(listing) {
                        Link("playapages.com/l/\(listing)", destination: url).foregroundStyle(Theme.kindText(.business))
                    } else {
                        Text(listing)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(Theme.tileText)
            }
            if let unsure = draft.unsure {
                DraftStrip(icon: "exclamationmark.triangle", title: "Helper not sure:", text: unsure,
                           fill: Theme.noteFill, border: Theme.noteBorder, color: Theme.noteText)
            }
            if let note = draft.note {
                DraftStrip(icon: "info.circle", title: "Before you send:", text: note, fill: Theme.beforeFill, border: Theme.beforeBorder,
                           color: Theme.beforeText, link: draft.noteLink)
            }
            if draft.stale {
                DraftStrip(icon: "clock", text: "They wrote again after this draft was made. Read their new message before sending.",
                           fill: Theme.staleFill, border: Theme.staleBorder, color: Theme.staleText)
            }
            if let problem = model.draftProblems[draft.id] {
                DraftStrip(icon: "exclamationmark.circle", text: problem, fill: Theme.staleFill, border: Theme.staleBorder, color: Theme.staleText)
            }
            HStack(alignment: .top, spacing: 20) {
                theirSide.frame(maxWidth: .infinity, alignment: .leading)
                replySide.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let did = draft.did {
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle().fill(Theme.cardBorder).frame(height: 1)
                    Text("\(Text("What the helper did:").fontWeight(.semibold)) \(did)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.tileText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                if editing {
                    Button("Save") {
                        model.editDraft(draft.id, text: edited)
                        model.editingDraft = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.personal)
                    .disabled(ShelfModel.cleanReply(edited).isEmpty)
                    Button("Cancel") { model.editingDraft = nil }
                } else {
                    Button(sendTitle) {
                        if draft.unsure != nil { confirming = true } else { Task { await model.sendDraft(draft.id) } }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.personal)
                    Button("Edit") {
                        edited = draft.text
                        model.editingDraft = draft.id
                    }
                    Button("Discard") { model.discardDraft(draft.id) }
                    if sending {
                        ProgressView().controlSize(.small).padding(.leading, 4)
                        Text("Sending…")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondaryText)
                    } else if draft.unsure != nil {
                        Text("Send asks once more because the helper wasn't sure.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.noteText)
                    }
                }
            }
            .controlSize(.large)
            .disabled(sending)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .onAppear { if editing && edited.isEmpty { edited = draft.text } } // back mid-edit (an account was shown, or Hide Chats): the edit stays John's until Save or Cancel
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.cardBorder))
        .confirmationDialog("The helper wasn't sure about this reply", isPresented: $confirming) {
            Button(sendTitle) { Task { await model.sendDraft(draft.id) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(draft.unsure ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(account?.name ?? "Removed account")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6).fill(account.map(Theme.color(for:)) ?? Theme.badgeMuted))
            Text(who)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
            // The number is always Chat Shelf's own reading of the chat, never the helper's; the chat's name shows too
            // when the helper's business name differs, so helper text can't hide who the reply goes to.
            // (A chat named by its number needs no second mention: the number shows next.)
            if draft.business != nil && draft.business != draft.chat && !DraftQueue.isNumber(draft.chat, draft.number) {
                Text("· WhatsApp: \(draft.chat)")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            if phone == nil || !DraftQueue.isNumber(who, draft.number) {
                Text("· \(phone ?? "number unknown")")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.tileText)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 8)
            Text("drafted \(AgentActivityView.time(draft.time))")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .fixedSize()
            Button("Open chat") { Task { await model.openDraftChat(draft.id) } }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.kindText(.business))
        }
    }

    /// Everything they wrote since John's last reply, each with its time and English; a photo or voice note as a grey label.
    private var theirSide: some View {
        VStack(alignment: .leading, spacing: 8) {
            label(draft.lastReplyTime.map { "Since your last reply (\($0))" } ?? "Since your last reply", color: Theme.secondaryText)
            VStack(alignment: .leading, spacing: 10) {
                if draft.theirMessages.isEmpty {
                    Text("Nothing from them since your last reply").foregroundStyle(Theme.secondaryText)
                }
                ForEach(Array(draft.theirMessages.enumerated()), id: \.offset) { _, message in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if let time = message.time { Text(time).foregroundStyle(Theme.secondaryText) }
                            if let media = message.media {
                                Text(Self.mediaLabel(media))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.chip))
                            }
                            let words = message.media == nil ? message.text : Self.caption(message.text)
                            if !words.isEmpty {
                                Text(words).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        english(message.english)
                    }
                }
                english(draft.theirEnglish)
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.primaryText)
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.theirBubble))
        }
    }

    /// The reply with its English, then its links: new, or already sent earlier in the chat.
    private var replySide: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("Your reply", color: Theme.replyText)
            if editing {
                TextEditor(text: $edited)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 80)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.replyBubble))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.personal))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.text).fixedSize(horizontal: false, vertical: true) // wraps instead of cutting the reply short
                    english(draft.english)
                }
                .font(.system(size: 13))
                .foregroundStyle(Theme.primaryText)
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.replyBubble))
            }
            label("Links in this reply", color: Theme.secondaryText)
            let links = DraftQueue.replyLinks(draft)
            if links.isEmpty {
                Text("None").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(links, id: \.shown) { link in
                Text("\(link.shown) · \(Text(link.sentAt.map { "already sent at \($0)" } ?? "new").foregroundStyle(link.sentAt == nil ? Theme.replyText : Theme.staleText))")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.primaryText)
                    .textSelection(.enabled)
            }
        }
    }

    /// "voice note 0:19" as "Voice note, 0:19: open the chat to hear it".
    static func mediaLabel(_ media: String) -> String {
        if media.hasPrefix("voice note") {
            let length = media.dropFirst("voice note".count).trimmingCharacters(in: .whitespaces)
            return "Voice note" + (length.isEmpty ? "" : ", \(length)") + ": open the chat to hear it"
        }
        if media.hasPrefix("message") { return "A message Chat Shelf can't show: open the chat" }
        return media.prefix(1).uppercased() + media.dropFirst() + ": open the chat to see it"
    }

    /// The words after a placeholder: "[photo] At the beach" as "At the beach".
    static func caption(_ text: String) -> String {
        text.replacingOccurrences(of: #"^\[[^\]]*\]\s*"#, with: "", options: .regularExpression)
    }

    private func label(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.4)
            .foregroundStyle(color)
    }

    @ViewBuilder
    private func english(_ text: String?) -> some View {
        if showEnglish, let text {
            Text("English: \(text)")
                .font(.system(size: 13).italic())
                .foregroundStyle(Theme.secondaryText)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A colored bar across a draft: the helper's doubt (amber), what to do before sending (blue), or a warning (red).
struct DraftStrip: View {
    let icon: String
    var title: String?
    let text: String
    let fill: Color
    let border: Color
    let color: Color
    var link: URL?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            Group {
                if let title { Text("\(Text(title).fontWeight(.semibold)) \(text)") } else { Text(text) }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let link {
                Link(Self.label(link), destination: link)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.kindText(.business))
                    .help(link.absoluteString)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(border))
    }

    /// "Open admin" for the admin page, else the whole address without "https://", so John always sees where it goes.
    static func label(_ url: URL) -> String {
        url.path == "/admin" ? "Open admin" : "Open " + (url.host ?? "") + (url.path == "/" ? "" : url.path)
    }
}
