import SwiftUI

/// "Add an account": Personal or Business, and a name for the sidebar.
struct AddAccountSheet: View {
    @ObservedObject var model: ShelfModel
    @State private var kind: AccountKind = .personal
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    init(model: ShelfModel) { self.model = model }

    var body: some View {
        SheetFrame(title: "Add a WhatsApp Account", action: "Add Account", canAct: canAdd, cancel: close, act: add) {
            FormRow("Type:") {
                Picker("Type", selection: $kind) {
                    ForEach(AccountKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            FormRow("Name:") {
                TextField("For example Home or Surf Shop", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            FormRow("") {
                Text("You'll sign in next, by scanning the code with your phone.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        SheetFrame(title: "Rename Account", action: "Rename", canAct: canSave, cancel: close, act: save) {
            FormRow("Name:") {
                TextField(account.name, text: $name)
                    .textFieldStyle(.roundedBorder)
            }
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

/// A Mac sheet: title on top, the form, then Cancel and the main button at the bottom right.
struct SheetFrame<Content: View>: View {
    let title: String
    let action: String
    let canAct: Bool
    let cancel: () -> Void
    let act: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.primaryText)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 12) { content }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(action, action: act)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAct)
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: Theme.sheetWidth)
        .background(Theme.sheet)
        .tint(Theme.personal)
    }
}

/// One form row: a right-aligned label, then its control.
struct FormRow<Control: View>: View {
    let label: String
    @ViewBuilder let control: Control
    init(_ label: String, @ViewBuilder control: () -> Control) {
        self.label = label
        self.control = control()
    }

    var body: some View {
        GridRow {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.primaryText)
                .gridColumnAlignment(.trailing)
                .frame(minWidth: 48, alignment: .trailing)
            control
        }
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
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Theme.personal : Theme.pill))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(on ? Color.clear : Theme.personal))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Quiet is on: no notifications. Click to turn it off. (⇧⌘D)" : "Turn on Quiet to hold back all notifications (⇧⌘D)")
        .accessibilityLabel("Quiet")
        .accessibilityValue(on ? "On" : "Off")
    }
}
