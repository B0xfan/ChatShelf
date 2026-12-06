import SwiftUI

/// "Add an account": WhatsApp, Personal or Business, and a name for the sidebar.
struct AddAccountSheet: View {
    @ObservedObject var model: ShelfModel
    @State private var kind: AccountKind = .personal
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(model: ShelfModel) { self.model = model }

    var body: some View {
        SheetFrame(title: "Add Account", action: "Add", canAct: canAdd, cancel: close, act: add) {
            FieldLabel("WhatsApp")
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Theme.color(for: kind))
                    .frame(width: 32, height: 32)
                    .overlay(Text("W").font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
                VStack(alignment: .leading, spacing: 1) {
                    Text("WhatsApp").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.primaryText)
                    Text("Personal or Business, each with its own login")
                        .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor.opacity(0.18), lineWidth: 3).padding(-2))
            .accessibilityElement(children: .combine)
            .padding(.bottom, 18)

            FieldLabel("Account type")
            Picker("Account type", selection: $kind) {
                ForEach(AccountKind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.bottom, 18)

            FieldLabel("Name on the sidebar")
            TextField("For example Home or Surf Shop", text: $name)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit(add)
            Text("You'll sign in next, in this account's own WhatsApp Web page.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .onAppear {
            if let preset = model.addPreset { kind = preset.kind; name = preset.name }
        }
    }

    private var canAdd: Bool { (try? AccountBook.clean(name)) != nil }

    private func add() {
        guard canAdd, (try? model.addAccount(name: name, kind: kind)) != nil else { return }
        close()
    }

    private func close() {
        model.sheet = nil
        dismiss()
    }
}

/// Rename an account.
struct RenameSheet: View {
    @ObservedObject var model: ShelfModel
    let account: Account
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(model: ShelfModel, account: Account) {
        self.model = model
        self.account = account
    }

    var body: some View {
        SheetFrame(title: "Rename Account", action: "Save", canAct: canSave, cancel: close, act: save) {
            FieldLabel("Name on the sidebar")
            TextField(account.name, text: $name)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .onSubmit(save)
        }
        .onAppear { name = account.name }
    }

    private var canSave: Bool { (try? AccountBook.clean(name)) != nil }

    private func save() {
        guard canSave, (try? model.rename(account.id, to: name)) != nil else { return }
        close()
    }

    private func close() {
        model.sheet = nil
        dismiss()
    }
}

struct SheetFrame<Content: View>: View {
    let title: String
    let action: String
    let canAct: Bool
    let cancel: () -> Void
    let act: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                HStack {
                    Button("Cancel", action: cancel)
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(action: act) { Text(action).fontWeight(.semibold) }
                        .buttonStyle(.plain)
                        .foregroundStyle(canAct ? Color.accentColor : Theme.secondaryText)
                        .disabled(!canAct)
                        .keyboardShortcut(.defaultAction)
                }
                .font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 20)
            .frame(height: 52)
            .background(Theme.sheetBar)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.headerLine).frame(height: 1) }

            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 22)
        }
        .frame(width: Theme.sheetWidth)
        .background(Theme.sheet)
    }
}

struct FieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .kerning(0.66)
            .foregroundStyle(Theme.secondaryText)
            .padding(.bottom, 8)
    }
}

/// The Quiet pill in the title bar. On, it holds back every notification.
struct QuietButton: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        let on = model.state.quiet
        Button { model.setQuiet(!on) } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "moon.fill" : "moon")
                    .font(.system(size: 11, weight: .semibold))
                Text("Quiet")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(on ? Color.white : Theme.primaryText)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.indigo : Theme.pill))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Color.clear : Theme.tileBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Quiet is on: no notifications. Click to turn it off. (⇧⌘D)" : "Turn on Quiet to hold back all notifications (⇧⌘D)")
        .accessibilityLabel("Quiet")
        .accessibilityValue(on ? "On" : "Off")
    }
}
