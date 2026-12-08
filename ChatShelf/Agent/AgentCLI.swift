import Foundation

/// The app binary is also its command line. With a command after it, it runs that command
/// against the running app and exits; without one, it opens the app.
///   chatshelf help                                   every command, with examples
///   chatshelf chats list --account Home --json       one JSON object on stdout
///   chatshelf mcp                                    an MCP server on stdin and stdout
/// Exit codes: 0 ok, 1 error, 2 usage, 3 not found, 4 app not running.
enum AgentCLI {
    /// nil when the app should open normally.
    static func runIfRequested() -> Int32? {
        // Pull out --json, --no-launch and --help where they stand as flags, never as another option's value.
        var words: [String] = []
        var flags: Set<String> = []
        let arguments = Array(CommandLine.arguments.dropFirst())
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            if ["--json", "--no-launch", "--help", "-h"].contains(word) {
                flags.insert(word == "-h" ? "--help" : word)
                index += 1
            } else if word.hasPrefix("--"), !words.isEmpty, index + 1 < arguments.count {
                words += [word, arguments[index + 1]]
                index += 2
            } else {
                words.append(word)
                index += 1
            }
        }
        // macOS, Xcode and the self-test pass flags like -NSDocumentRevisionsDebugMode or --selftest: open the app.
        if flags.isEmpty, words.first.map({ $0.hasPrefix("-") && $0 != "--version" }) ?? true { return nil }
        let json = flags.contains("--json")
        if words.isEmpty { words = ["help"] }
        if flags.contains("--help"), words.count == 1 || AgentCommands.all.contains(where: { $0.name == words.joined(separator: " ") }) {
            words.insert("help", at: 0)
        }
        let first = words[0]
        do {
            switch first {
            case "help", "--help", "-h":
                return help(Array(words.dropFirst()), json: json)
            case "--version", "version":
                let plist = AgentBinary.url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
                let version = NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String ?? "dev"
                print(json ? JSON.string(["version": version]) : "chatshelf \(version)")
                return 0
            case "mcp":
                AgentMCP.serve()
                return 0
            default:
                return try run(words, json: json, launch: !flags.contains("--no-launch"), help: flags.contains("--help"))
            }
        } catch let error as AgentError {
            fail(error, json: json)
            return error.exit
        } catch {
            fail(.invalid(error.localizedDescription), json: json)
            return 1
        }
    }

    private static func run(_ words: [String], json: Bool, launch: Bool, help: Bool) throws -> Int32 {
        // The longest command name that matches the first words: "chats list".
        guard let command = AgentCommands.all
            .filter({ words.starts(with: $0.name.split(separator: " ").map(String.init)) })
            .max(by: { $0.name.count < $1.name.count }) else {
            throw AgentError.usage("unknown command \"\(words.prefix(2).joined(separator: " "))\". Run `chatshelf help`")
        }
        let rest = Array(words.dropFirst(command.name.split(separator: " ").count))
        if help {
            print(usage(command))
            return 0
        }
        let values = try parse(rest, for: command)
        let request: JSONObject = ["command": command.name, "args": values, "agent": ProcessInfo.processInfo.environment["CHATSHELF_AGENT"]
                                   ?? (ProcessInfo.processInfo.environment["CLAUDECODE"] != nil ? "Claude" : "Agent")]
        let reply = try AgentSocket.send(JSON.data(request), launch: launch, within: AgentCommands.answerWithin(command.name, values))
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? JSONObject else {
            throw AgentError.invalid("Chat Shelf sent no answer")
        }
        if object["ok"] as? Bool == true {
            let result = object["result"] ?? [:]
            print(json ? JSON.string(result) : human(result))
            return 0
        }
        let error = object["error"] as? JSONObject ?? [:]
        let code = error["code"] as? String ?? "error"
        throw AgentError(code: code, message: error["message"] as? String ?? "unknown error", exit: AgentError.exitCodes[code] ?? 1)
    }

    /// --name value pairs, checked against the command's params.
    static func parse(_ words: [String], for command: AgentCommand) throws -> [String: String] {
        var values: [String: String] = [:]
        var repeated: [String: [String]] = [:]
        var index = 0
        while index < words.count {
            let word = words[index]
            guard word.hasPrefix("--") else { throw AgentError.usage("unexpected \"\(word)\". Run `chatshelf \(command.name) --help`") }
            let name = String(word.dropFirst(2))
            guard let param = command.params.first(where: { $0.name == name }) else {
                throw AgentError.usage("\(command.name) has no option --\(name). Run `chatshelf \(command.name) --help`")
            }
            guard index + 1 < words.count else { throw AgentError.usage("--\(name) needs a value") }
            if param.repeatable { repeated[name, default: []].append(words[index + 1]) } else { values[name] = words[index + 1] }
            index += 2
        }
        for (name, list) in repeated { values[name] = list.count == 1 ? list[0] : JSON.string(list) }
        for param in command.params where param.secret && values[param.name] == "-" {
            values[param.name] = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for param in command.params where param.required && values[param.name] == nil {
            throw AgentError.usage("missing --\(param.name). Example: \(command.example)")
        }
        return values
    }

    // MARK: Help

    private static func help(_ words: [String], json: Bool) -> Int32 {
        if json {
            print(JSON.string(["commands": AgentCommands.all.map(schema)]))
            return 0
        }
        if let command = AgentCommands.all.first(where: { $0.name == words.joined(separator: " ") }) {
            print(usage(command))
            return 0
        }
        var lines = ["chatshelf: read John's WhatsApp chats in Chat Shelf and draft replies for him to send.",
                     "Replies are never sent by an agent: they wait on Chat Shelf's Drafts page until John presses Send.", ""]
        let width = (AgentCommands.all.map(\.name.count).max() ?? 0) + 2
        for command in AgentCommands.all {
            lines.append("  " + command.name.padding(toLength: width, withPad: " ", startingAt: 0) + command.summary)
        }
        lines += ["", "Every command takes --json. More: chatshelf help <command>, chatshelf help --json.",
                  "Set CHATSHELF_AGENT to your name to show it in Chat Shelf's Agent Activity window.",
                  "Exit codes: 0 ok, 1 error, 2 usage, 3 not found, 4 app not running."]
        print(lines.joined(separator: "\n"))
        return 0
    }

    static func usage(_ command: AgentCommand) -> String {
        var lines = [command.summary, "", "  chatshelf \(command.name)" + command.params.map { param in
            let shown = "--\(param.name) <\(param.kind.rawValue)>" + (param.repeatable ? "..." : "")
            return " " + (param.required ? shown : "[\(shown)]")
        }.joined()]
        if !command.params.isEmpty { lines.append("") }
        let width = max(12, (command.params.map(\.name.count).max() ?? 0) + 4)
        for param in command.params {
            lines.append("  " + ("--" + param.name).padding(toLength: width, withPad: " ", startingAt: 0) + param.help)
        }
        lines += ["", "Example: \(command.example)"]
        return lines.joined(separator: "\n")
    }

    static func schema(_ command: AgentCommand) -> JSONObject {
        var properties: JSONObject = [:]
        for param in command.params {
            properties[param.name] = param.repeatable
                ? ["type": ["string", "array"], "items": ["type": "string"], "description": param.help] as JSONObject
                : ["type": param.kind.rawValue, "description": param.help] as JSONObject
        }
        return ["name": command.name, "description": command.summary + " Example: " + command.example,
                "readOnly": command.readOnly,
                "inputSchema": ["type": "object", "properties": properties,
                                "required": command.params.filter(\.required).map(\.name)]]
    }

    // MARK: Output

    /// Short plain lines for people. Agents use --json.
    private static func human(_ result: Any) -> String {
        if let items = (result as? JSONObject)?.values.first(where: { $0 is [JSONObject] }) as? [JSONObject] {
            return items.isEmpty ? "(none)" : items.map(line).joined(separator: "\n")
        }
        if let object = result as? JSONObject { return line(object) }
        return "\(result)"
    }

    private static func line(_ object: JSONObject) -> String {
        let first = ["id", "name", "chat", "sender"]
        return object.keys.sorted { a, b in (first.firstIndex(of: a) ?? 9, a) < (first.firstIndex(of: b) ?? 9, b) }
            .map { key in
                let value = object[key]
                if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                    return "\(key): \(number.boolValue ? "yes" : "no")"
                }
                return "\(key): \(value.map { "\($0)" } ?? "")"
            }
            .joined(separator: "  ")
    }

    private static func fail(_ error: AgentError, json: Bool) {
        if json { print(JSON.string(error.json)) } else { FileHandle.standardError.write(Data("chatshelf: \(error.message)\n".utf8)) }
    }
}
