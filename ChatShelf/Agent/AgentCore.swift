import AppKit
import Foundation

// The agent door: one list of commands (AgentCommands.swift) that the CLI, its help
// and the MCP server all read. Commands run inside the running app, on the main actor.

typealias JSONObject = [String: Any]

/// One thing an agent can do. Names are "<noun> <verb>": "chats list".
struct AgentCommand {
    struct Param {
        enum Kind: String { case string, integer, boolean }
        var name: String
        var kind: Kind = .string
        var required = false
        /// Given more than once, the CLI passes the values on as a JSON list.
        var repeatable = false
        /// Given as "-", the CLI reads it from standard input, so a key never shows in the list of running processes.
        var secret = false
        var help: String
    }

    var name: String
    var summary: String
    var params: [Param] = []
    var example: String
    /// Only reads. Agents may run it without asking.
    var readOnly = false
    /// False for `wait`, so a waiting agent doesn't hold up the others.
    var queued = true
    /// False: the command line only, never offered or run over MCP.
    var mcp = true
    /// The line for Agent Activity, from the arguments and the result. Commands that only look at counts or settings have none.
    var log: ((Args, JSONObject) -> String)?
    var run: @MainActor (Args, ShelfModel) async throws -> Any
}

/// The values a command was called with.
struct Args {
    var values: [String: String]
    /// Who asked, for Agent Activity and the agent notification.
    var agent = "Agent"

    func string(_ name: String) -> String? { values[name] }

    func required(_ name: String) throws -> String {
        guard let value = values[name], !value.isEmpty else { throw AgentError.usage("missing --\(name)") }
        return value
    }

    /// nil when the flag was not given. Takes on/off, true/false, yes/no.
    func bool(_ name: String) throws -> Bool? {
        guard let raw = values[name] else { return nil }
        switch raw.lowercased() {
        case "on", "true", "yes", "1": return true
        case "off", "false", "no", "0": return false
        default: throw AgentError.usage("--\(name) must be on or off, not \"\(raw)\"")
        }
    }

    func int(_ name: String, default fallback: Int) throws -> Int {
        guard let raw = values[name] else { return fallback }
        guard let value = Int(raw), value > 0 else { throw AgentError.usage("--\(name) must be a whole number above 0, not \"\(raw)\"") }
        return value
    }
}

/// An error with a stable code an agent can branch on, a message that says how to fix it,
/// and the exit code the CLI returns.
struct AgentError: Error {
    var code: String
    var message: String
    var exit: Int32

    static func usage(_ message: String) -> AgentError { AgentError(code: "usage", message: message, exit: 2) }
    static func notFound(_ message: String) -> AgentError { AgentError(code: "not_found", message: message, exit: 3) }
    static func invalid(_ message: String) -> AgentError { AgentError(code: "invalid", message: message, exit: 1) }
    static func unavailable(_ message: String) -> AgentError { AgentError(code: "app_unavailable", message: message, exit: 4) }

    /// Settings › Agents › Agent access is off: every request gets this.
    static let accessOff = AgentError(code: "access_off", message: "Agent access is turned off in Chat Shelf.", exit: 1)

    static let exitCodes: [String: Int32] = ["usage": 2, "not_found": 3, "app_unavailable": 4]

    var json: JSONObject { ["ok": false, "error": ["code": code, "message": message]] }
}

/// Runs one request from the socket inside the app.
@MainActor
enum AgentRouter {
    private static var queue: Task<Void, Never>?

    /// Runs requests one at a time, so two agents can't click different chats in the same page at once.
    static func handle(_ request: Data, model: ShelfModel) async -> Data {
        let name = (try? JSONSerialization.jsonObject(with: request) as? JSONObject)?["command"] as? String
        if AgentCommands.all.first(where: { $0.name == name })?.queued == false { return await run(request, model: model) }
        return await oneAtATime { await run(request, model: model) }
    }

    /// The same line agents wait in. A reply from a notification joins it too.
    static func oneAtATime<T: Sendable>(_ work: @escaping @MainActor () async -> T) async -> T {
        let previous = queue
        let task = Task { @MainActor in
            await previous?.value
            return await work()
        }
        queue = Task { _ = await task.value }
        return await task.value
    }

    /// A request is {"command": "chats list", "args": {"account": "Home"}, "agent": "claude-code"}.
    private static func run(_ request: Data, model: ShelfModel) async -> Data {
        let reply: JSONObject
        do {
            guard model.state.agentAccess else { throw AgentError.accessOff }
            guard let object = try? JSONSerialization.jsonObject(with: request) as? JSONObject,
                  let name = object["command"] as? String else { throw AgentError.usage("bad request") }
            guard let command = AgentCommands.all.first(where: { $0.name == name }) else {
                throw AgentError.usage("unknown command \"\(name)\". Run `chatshelf help`")
            }
            let args = Args(values: object["args"] as? [String: String] ?? [:], agent: ActivityLog.agentName(object["agent"] as? String))
            let result = try await command.run(args, model)
            if let what = command.log?(args, result as? JSONObject ?? [:]) {
                let place = command.params.contains { $0.name == "account" } ? (try? AgentCommands.account(args, model).name) ?? "" : "All accounts"
                model.logActivity(agent: args.agent, what: what, account: place)
            }
            reply = ["ok": true, "result": result]
        } catch let error as AgentError {
            reply = error.json
        } catch {
            reply = AgentError.invalid(error.localizedDescription).json
        }
        // Agents never get a Playa Pages sign-in link, whatever the command (chat previews, messages, the box's text).
        return JSON.data(AgentText.hidingSignInLinks(reply))
    }
}

enum JSON {
    static func data(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }

    static func string(_ object: Any) -> String { String(decoding: data(object), as: UTF8.self) }
}

enum AgentBinary {
    /// The app's binary, with the ~/.local/bin link followed.
    static var url: URL {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        let path = _NSGetExecutablePath(&buffer, &size) == 0 ? String(cString: buffer) : CommandLine.arguments[0]
        return URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }

    /// Chat Shelf.app, three folders up from the binary.
    static var bundle: URL { url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
}
