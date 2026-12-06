import Foundation

/// The list of accounts on the shelf and which one is showing.
struct AccountBook: Codable, Equatable {
    enum Problem: Error, Equatable {
        case emptyName
        case unknownAccount
    }

    static let maxNameLength = 40

    private(set) var accounts: [Account] = []
    private(set) var selectedID: UUID?

    init() {}

    var selected: Account? { selectedID.flatMap(account) }

    func account(_ id: UUID) -> Account? {
        accounts.first { $0.id == id }
    }

    /// Adds an account with a fresh data store and shows it.
    @discardableResult
    mutating func add(name: String, kind: AccountKind) throws -> Account {
        let clean = try Self.clean(name)
        var dataStoreID = UUID()
        // UUIDs don't repeat in practice; this just makes the promise explicit.
        while accounts.contains(where: { $0.dataStoreID == dataStoreID }) { dataStoreID = UUID() }
        let account = Account(name: clean, kind: kind, dataStoreID: dataStoreID)
        accounts.append(account)
        selectedID = account.id
        return account
    }

    mutating func rename(_ id: UUID, to name: String) throws {
        let clean = try Self.clean(name)
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { throw Problem.unknownAccount }
        accounts[index].name = clean
    }

    mutating func setKind(_ id: UUID, to kind: AccountKind) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].kind = kind
    }

    /// Takes the account off the shelf. Returns it, so the caller can delete its data store.
    mutating func remove(_ id: UUID) -> Account? {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = accounts.remove(at: index)
        if selectedID == id {
            selectedID = accounts.isEmpty ? nil : accounts[min(index, accounts.count - 1)].id
        }
        return removed
    }

    mutating func select(_ id: UUID?) {
        guard let id else { return }
        if account(id) != nil { selectedID = id }
    }

    mutating func setMuted(_ id: UUID, _ muted: Bool) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].muted = muted
    }

    mutating func setColor(_ id: UUID, _ color: AccountColor?) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].color = color
    }

    mutating func setZoom(_ id: UUID, _ zoom: Double) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].zoom = TextSize.clamp(zoom)
    }

    /// Puts the account where `target` is now: above it when moving up, below it when moving down.
    mutating func move(_ id: UUID, to target: UUID) {
        guard let from = accounts.firstIndex(where: { $0.id == id }),
              let to = accounts.firstIndex(where: { $0.id == target }), from != to else { return }
        accounts.insert(accounts.remove(at: from), at: to)
    }

    /// The account one place above (-1) or below (+1), if there is one.
    func neighbor(of id: UUID, _ step: Int) -> UUID? {
        guard let index = accounts.firstIndex(where: { $0.id == id }), accounts.indices.contains(index + step) else { return nil }
        return accounts[index + step].id
    }

    /// After loading from disk: a selection that points nowhere falls back to the first account.
    mutating func repair() {
        if selectedID.flatMap(account) == nil { selectedID = accounts.first?.id }
    }

    static func clean(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Problem.emptyName }
        return String(trimmed.prefix(maxNameLength))
    }

    private enum CodingKeys: String, CodingKey { case accounts, selectedID }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accounts = try container.decodeIfPresent([Account].self, forKey: .accounts) ?? []
        selectedID = try container.decodeIfPresent(UUID.self, forKey: .selectedID)
        repair()
    }
}
