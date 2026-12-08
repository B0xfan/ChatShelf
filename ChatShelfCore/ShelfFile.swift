import Foundation

/// Saves the shelf as accounts.json in Application Support (inside the app's sandbox container).
struct ShelfFile {
    let directory: URL

    var url: URL { directory.appendingPathComponent("accounts.json") }

    /// ~/Library/Containers/com.johnhesch.chatshelf/Data/Library/Application Support/Chat Shelf
    static func standard() -> ShelfFile {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return ShelfFile(directory: base.appendingPathComponent("Chat Shelf", isDirectory: true))
    }

    func load() -> ShelfState {
        guard let data = try? Data(contentsOf: url) else { return ShelfState() }
        do {
            return try JSONDecoder().decode(ShelfState.self, from: data)
        } catch {
            // Keep the damaged file for a look later instead of overwriting it.
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = directory.appendingPathComponent("accounts.damaged-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            return ShelfState()
        }
    }

    /// The key chatshelf:// links are signed with, shared only with Playa Pages' Worker. Its own file, readable by the owner only.
    var linkKeyURL: URL { directory.appendingPathComponent("link-key") }

    func loadLinkKey() -> String? {
        (try? String(contentsOf: linkKeyURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func forgetLinkKey() { try? FileManager.default.removeItem(at: linkKeyURL) }

    func saveLinkKey(_ key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        forgetLinkKey()
        // Created owner-only (0600) in one step, so it is never readable by others, even for an instant.
        let fd = open(linkKeyURL.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        let bytes = Array(key.utf8)
        guard write(fd, bytes, bytes.count) == bytes.count else { throw CocoaError(.fileWriteUnknown) }
    }

    func save(_ state: ShelfState) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: url, options: .atomic)
    }
}
