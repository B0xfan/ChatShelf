import Foundation

/// A small MCP server over stdin and stdout (JSON-RPC, one message per line).
/// Every AgentCommand becomes a tool ("chats list" -> "chats_list"), and each call goes
/// to the running app, like the CLI. Register it once:
///   claude mcp add --scope user chatshelf -- "/Applications/Chat Shelf.app/Contents/MacOS/ChatShelf" mcp
enum AgentMCP {
    /// The client's own name from `initialize` ("claude-code"), shown in Agent Activity.
    private static var client: String?
    /// Answers from several threads must not mix on stdout.
    private static let output = NSLock()
    /// Calls still running, so their answers go out before the server ends.
    private static let calls = DispatchGroup()

    static func serve() {
        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let message = try? JSONSerialization.jsonObject(with: data) as? JSONObject else { continue }
            // Notifications have no id and get no answer.
            guard let id = message["id"] else { continue }
            let method = message["method"] as? String ?? ""
            let params = message["params"] as? JSONObject ?? [:]
            if method == "tools/call" {
                // Each call on its own thread, so a long `wait` doesn't hold up pings and other calls.
                calls.enter()
                Thread.detachNewThread {
                    answer(["jsonrpc": "2.0", "id": id, "result": call(params)])
                    calls.leave()
                }
                continue
            }
            var reply: JSONObject = ["jsonrpc": "2.0", "id": id]
            switch method {
            case "initialize":
                client = (params["clientInfo"] as? JSONObject)?["name"] as? String
                reply["result"] = [
                    "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                    "capabilities": ["tools": [:] as JSONObject],
                    "serverInfo": ["name": "chatshelf", "version": "1.0"],
                    "instructions": "Read John's WhatsApp chats in Chat Shelf and draft replies. Drafts wait on Chat Shelf's Drafts page, not in WhatsApp's message box: John checks each one and presses Send himself. Give the English of a reply or message that isn't in English, and a note for anything John must do before sending.",
                ] as JSONObject
            case "ping":
                reply["result"] = [:] as JSONObject
            case "tools/list":
                reply["result"] = ["tools": AgentCommands.all.filter(\.mcp).map(tool)]
            default:
                reply["error"] = ["code": -32601, "message": "unknown method \(method)"] as JSONObject
            }
            answer(reply)
        }
        calls.wait()
    }

    private static func answer(_ reply: JSONObject) {
        output.lock()
        defer { output.unlock() }
        print(JSON.string(reply))
        fflush(stdout)
    }

    private static func tool(_ command: AgentCommand) -> JSONObject {
        var schema = AgentCLI.schema(command)
        schema["name"] = command.name.replacingOccurrences(of: " ", with: "_")
        schema["annotations"] = ["readOnlyHint": command.readOnly, "destructiveHint": false]
        schema["readOnly"] = nil
        return schema
    }

    private static func call(_ params: JSONObject) -> JSONObject {
        let name = (params["name"] as? String ?? "").replacingOccurrences(of: "_", with: " ")
        // A list (--their-english, one line per message) stays a JSON list, which the command reads as one.
        let arguments = (params["arguments"] as? JSONObject ?? [:]).mapValues { $0 is [Any] ? JSON.string($0) : "\($0)" }
        do {
            guard AgentCommands.all.contains(where: { $0.name == name && $0.mcp }) else { throw AgentError.usage("unknown tool \(name)") }
            let request: JSONObject = ["command": name, "args": arguments, "agent": client ?? "Agent"]
            let reply = try AgentSocket.send(JSON.data(request), launch: true, within: AgentCommands.answerWithin(name, arguments))
            let object = (try? JSONSerialization.jsonObject(with: reply) as? JSONObject) ?? [:]
            let ok = object["ok"] as? Bool == true
            return ["content": [["type": "text", "text": JSON.string(ok ? object["result"] ?? [:] : object["error"] ?? [:])]], "isError": !ok]
        } catch let error as AgentError {
            return ["content": [["type": "text", "text": JSON.string(error.json)]], "isError": true]
        } catch {
            return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
    }
}
