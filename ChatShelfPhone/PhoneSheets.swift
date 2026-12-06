import SwiftUI

struct AddAccountSheet: View {
    @ObservedObject var model: PhoneModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = AccountKind.personal
    /// None until a color is tapped: the color then follows the kind (green or teal).
    @State private var picked: AccountColor?
    @FocusState private var nameFocused: Bool

    private var color: AccountColor { picked ?? (kind == .business ? .teal : .green) }
    private var canAdd: Bool { (try? AccountBook.clean(name)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text(kind == .business ? "Business" : "Personal"))
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .onChange(of: name) { _, typed in if typed.count > AccountBook.maxNameLength { name = String(typed.prefix(AccountBook.maxNameLength)) } }
                } header: { Text("Name") } footer: { Text("Only you see this name.") }

                Section("Kind") {
                    Picker("Kind", selection: $kind) {
                        ForEach(AccountKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section("Color") {
                    HStack {
                        ForEach(AccountColor.allCases, id: \.self) { option in
                            Button { picked = option } label: {
                                Circle().fill(PhoneTheme.color(option)).frame(width: 36, height: 36)
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(option == color ? PhoneTheme.color(option) : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(option.label)
                            .accessibilityAddTraits(option == color ? .isSelected : [])
                            if option != AccountColor.allCases.last { Spacer(minLength: 0) }
                        }
                    }
                }

                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Text(PhoneTheme.initials(name.isEmpty ? kind.label : name))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(PhoneTheme.color(color), in: RoundedRectangle(cornerRadius: 11))
                            .accessibilityHidden(true)
                        Text("Next, WhatsApp's sign-in page opens for this account. It keeps its own login, separate from your other accounts.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Add Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).fontWeight(.semibold).disabled(!canAdd) }
            }
            .onAppear {
                name = model.addPreset ?? ""
                nameFocused = model.addPreset == nil
            }
        }
    }

    private func add() {
        guard (try? model.addAccount(name: name, kind: kind, color: color)) != nil else { return }
        dismiss()
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: PhoneModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("New message alerts", isOn: Binding(get: { model.state.notificationsOn }, set: model.setNotifications))
                    Toggle("Sound", isOn: Binding(get: { model.state.soundOn }, set: model.setSound))
                        .disabled(!model.state.notificationsOn)
                    Toggle("Quiet", isOn: Binding(get: { model.state.quiet }, set: model.setQuiet))
                } header: { Text("Notifications") } footer: {
                    Text("Alerts come while Chat Shelf is open. Muted accounts never alert.")
                }

                Section("Look") {
                    Picker("Appearance", selection: Binding(get: { model.state.appearance }, set: model.setAppearance)) {
                        ForEach(AppearanceChoice.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }

                Section {
                    Toggle("Hide chats when I leave", isOn: Binding(get: { model.state.hideWhenLeaving }, set: model.setHideWhenLeaving))
                } header: { Text("Privacy") } footer: {
                    Text("Chats are covered in the app switcher and when you come back. Tap Show Chats to see them.")
                }

                Section {
                    Text("Agents use Chat Shelf on your Mac").foregroundStyle(.secondary)
                } header: { Text("Agents") } footer: {
                    Text("Reading chats and typing replies stays on the Mac.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
        }
    }
}
