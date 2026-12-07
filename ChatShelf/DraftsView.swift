import SwiftUI
import WebKit

/// The Drafts button under the accounts in the sidebar, with the number of drafts waiting.
struct DraftsTile: View {
    let count: Int
    let selected: Bool

    var body: some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Theme.replyBubble)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.personal, lineWidth: selected ? 2 : 0))
                .frame(width: 40, height: 40)
                .overlay(Image(systemName: "text.bubble")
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
            Text("Drafts")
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
        .accessibilityLabel(count == 1 ? "Drafts, 1 waiting" : "Drafts, \(count) waiting")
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

struct DraftCard: View {
    @ObservedObject var model: ShelfModel
    let draft: Draft
    let account: Account?
    let showEnglish: Bool
    @State private var edited = ""

    private var editing: Bool { model.editingDraft == draft.id }

    var body: some View {
        let sending = model.draftsSending.contains(draft.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(account?.name ?? "Removed account")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6).fill(account.map(Theme.color(for:)) ?? Theme.badgeMuted))
                Text(draft.chat)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                Text("· drafted \(AgentActivityView.time(draft.time))")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("Open chat") { Task { await model.openDraftChat(draft.id) } }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.kindText(.business))
            }
            if let note = draft.note {
                DraftStrip(icon: "exclamationmark.triangle", text: note, fill: Theme.noteFill, border: Theme.noteBorder,
                           color: Theme.noteText, link: draft.noteLink)
            }
            if draft.stale {
                DraftStrip(icon: "clock", text: "They wrote again after this draft was made. Read their new message before sending.",
                           fill: Theme.staleFill, border: Theme.staleBorder, color: Theme.staleText)
            }
            if let problem = model.draftProblems[draft.id] {
                DraftStrip(icon: "exclamationmark.circle", text: problem, fill: Theme.staleFill, border: Theme.staleBorder, color: Theme.staleText)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    label(draft.theirTime.map { "They wrote · \($0)" } ?? "They wrote", color: Theme.secondaryText)
                    bubble(draft.theirText ?? "Nothing from them yet", fill: Theme.theirBubble)
                    english(draft.theirEnglish)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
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
                        bubble(draft.text, fill: Theme.replyBubble)
                        english(draft.english)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    Button(draft.stale ? "Send Anyway" : "Send") { Task { await model.sendDraft(draft.id) } }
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
    }

    private func label(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.4)
            .foregroundStyle(color)
    }

    private func bubble(_ text: String, fill: Color) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.primaryText)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true) // wraps instead of cutting the reply short
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(fill))
    }

    @ViewBuilder
    private func english(_ text: String?) -> some View {
        if showEnglish, let text {
            Text("Helper's English: \(text)")
                .font(.system(size: 13).italic())
                .foregroundStyle(Theme.secondaryText)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
    }
}

/// A colored line across a draft: the helper's note (amber), or a warning (red).
struct DraftStrip: View {
    let icon: String
    let text: String
    let fill: Color
    let border: Color
    let color: Color
    var link: URL?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            Text(text)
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

    /// The whole address without "https://", so John always sees where it goes: "Open playapages.com/admin".
    static func label(_ url: URL) -> String {
        "Open " + (url.host ?? "") + (url.path == "/" ? "" : url.path)
    }
}
