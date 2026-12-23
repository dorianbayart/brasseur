import Foundation

/// `brasseur mcp` : serveur MCP (JSON-RPC, une ligne par message, sur l'entrée et la sortie standard).
/// Chaque outil est une commande de `brasseur`, confiée à l'app ouverte comme depuis le Terminal.
enum MCPServer {
    private static let supportedVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let output = NSLock()
    private static let calls = DispatchGroup()

    static func run() -> Never {
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty,
                  let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
                if !line.isEmpty { send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]]) }
                continue
            }
            handle(message)
        }
        // Entrée fermée : le client est parti. Les opérations lancées continuent dans l'app.
        _ = calls.wait(timeout: .now() + 1)
        exit(0)
    }

    private static func send(_ object: [String: Any]) {
        let data = ControlSocket.encode(object)
        output.lock()
        FileHandle.standardOutput.write(data)
        output.unlock()
    }

    private static func reply(_ id: Any, _ result: [String: Any]) {
        send(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private static func handle(_ message: [String: Any]) {
        let method = message["method"] as? String ?? ""
        let params = message["params"] as? [String: Any] ?? [:]
        // Sans id, c'est une notification : pas de réponse.
        guard let id = message["id"] else { return }
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            reply(id, [
                "protocolVersion": supportedVersions.contains(asked) ? asked : "2025-06-18",
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "brasseur", "title": "Brasseur", "version": AppDelegate.version],
                "instructions": instructions,
            ])
        case "ping":
            reply(id, [:])
        case "tools/list":
            reply(id, ["tools": tools.map(\.definition)])
        case "tools/call":
            calls.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { calls.leave() }
                reply(id, call(params))
            }
        default:
            send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
        }
    }

    private static func call(_ params: [String: Any]) -> [String: Any] {
        let name = params["name"] as? String ?? ""
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        guard let tool = tools.first(where: { $0.name == name }) else {
            return ["content": [["type": "text", "text": "Unknown tool: \(name)"]], "isError": true]
        }
        let (command, args) = tool.request(arguments)
        let token = (params["_meta"] as? [String: Any])?["progressToken"]
        var progress = 0
        let response: [String: Any]
        do {
            response = try ControlClient.send(command, args) { log in
                // Avancement : chaque ligne du journal, pour qu'une longue mise à jour ne paraisse pas bloquée.
                guard let token, let text = log["text"] as? String, log["kind"] as? String != "output" else { return }
                progress += 1
                send(["jsonrpc": "2.0", "method": "notifications/progress",
                      "params": ["progressToken": token, "progress": progress, "message": text]])
            }
        } catch let error as ControlClient.Unreachable {
            return ["content": [["type": "text", "text": error.message]], "isError": true]
        } catch {
            return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
        var body: [String: Any] = ["ok": response["ok"] as? Bool ?? false]
        for key in ["result", "error", "errors"] { if let value = response[key] { body[key] = value } }
        if let errors = body["errors"] as? [Any], errors.isEmpty { body["errors"] = nil }
        // Le journal de l'opération, sans les centaines de lignes de téléchargement (sauf pour brew doctor).
        if let log = response["log"] as? [[String: Any]] {
            let kept = log.filter { command == "doctor" || $0["kind"] as? String != "output" }
                .compactMap { $0["text"] as? String }
            if !kept.isEmpty { body["log"] = Array(kept.suffix(200)) }
        }
        let data = (try? JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return ["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]],
                "isError": !(response["ok"] as? Bool ?? false)]
    }

    private static let instructions = """
    Brasseur manages Homebrew on this Mac (apps and formulae). Prefer these tools to running brew yourself: \
    they go through the Brasseur app, so they respect the user's release delay, ignored packages, pinned packages \
    and apps in use, never run two brew operations at once, and show up in Brasseur's log. \
    Updates leave out packages in use unless quit_apps is true (open apps are quit, then relaunched: ask the user first). \
    When an operation needs the administrator password, Brasseur asks the user in a window on the Mac (Touch ID or typing); \
    a password given less than 15 minutes ago is reused. Operations wait until they are finished unless wait is false.
    """

    // MARK: Outils

    private struct Tool {
        let name: String
        let title: String
        let description: String
        var properties: [String: [String: Any]] = [:]
        var required: [String] = []
        var readOnly = false
        var destructive = false
        let request: ([String: Any]) -> (String, [String: Any])

        var definition: [String: Any] {
            var schema: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { schema["required"] = required }
            return [
                "name": name, "title": title, "description": description, "inputSchema": schema,
                "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": destructive,
                                "idempotentHint": readOnly, "openWorldHint": !readOnly],
            ]
        }
    }

    private static let wait: [String: Any] = ["type": "boolean", "description": "Wait until the operation is finished (default true). False returns as soon as it is queued."]
    private static let kind: [String: Any] = ["type": "string", "enum": ["cask", "formula"], "description": "cask (app) or formula. Needed only when a name is both."]

    /// Copie les arguments donnés, sous le nom qu'attend l'app.
    private static func pick(_ arguments: [String: Any], _ keys: [String: String]) -> [String: Any] {
        var args: [String: Any] = [:]
        for (from, to) in keys { if let value = arguments[from] { args[to] = value } }
        return args
    }

    private static let tools: [Tool] = [
        Tool(name: "status", title: "Status",
             description: "Updates waiting to be installed, apps waiting for the end of the release delay, operation in progress and queue, last check.",
             readOnly: true) { _ in ("status", [:]) },
        Tool(name: "list_packages", title: "List installed packages",
             description: "Installed apps (casks) and formulae, with versions, whether they are outdated, in use, ignored or pinned.",
             properties: ["kind": kind, "outdated_only": ["type": "boolean"]], readOnly: true) {
            ("list", pick($0, ["kind": "kind", "outdated_only": "outdated"]))
        },
        Tool(name: "check_for_updates", title: "Check for updates",
             description: "Runs brew update and reads what is outdated again, then returns the status.",
             properties: ["wait": wait]) { ("check", pick($0, ["wait": "wait"])) },
        Tool(name: "upgrade", title: "Update packages",
             description: "Updates the named packages, or all waiting updates with all=true (apps waiting for the release delay are left out of all). Packages in use are left out unless quit_apps=true, which quits open apps and relaunches them afterwards and restarts services: ask the user before.",
             properties: ["names": ["type": "array", "items": ["type": "string"]], "all": ["type": "boolean"],
                          "quit_apps": ["type": "boolean"], "wait": wait]) {
            ("upgrade", pick($0, ["names": "names", "all": "all", "quit_apps": "quitApps", "wait": "wait"]))
        },
        Tool(name: "install", title: "Install a package",
             description: "Installs an app (cask) or a formula. Use search first if the exact name is not known.",
             properties: ["name": ["type": "string"], "kind": kind, "wait": wait], required: ["name"]) {
            ("install", pick($0, ["name": "name", "kind": "kind", "wait": "wait"]))
        },
        Tool(name: "uninstall", title: "Uninstall a package",
             description: "Uninstalls an app or a formula. zap=true also deletes the app's settings and data: ask the user before.",
             properties: ["name": ["type": "string"], "kind": kind, "zap": ["type": "boolean"], "wait": wait],
             required: ["name"], destructive: true) {
            ("uninstall", pick($0, ["name": "name", "kind": "kind", "zap": "zap", "wait": "wait"]))
        },
        Tool(name: "set_ignored", title: "Ignore updates",
             description: "Stops offering updates of an installed package (ignored=true), or offers them again (ignored=false).",
             properties: ["name": ["type": "string"], "kind": kind, "ignored": ["type": "boolean"]], required: ["name", "ignored"]) { arguments in
            let ignored = arguments["ignored"] as? Bool ?? true
            return (ignored ? "ignore" : "unignore", pick(arguments, ["name": "name", "kind": "kind"]))
        },
        Tool(name: "search", title: "Search Homebrew",
             description: "Searches apps and formulae by name and description; tells which ones are installed.",
             properties: ["query": ["type": "string"]], required: ["query"], readOnly: true) {
            ("search", pick($0, ["query": "query"]))
        },
        Tool(name: "package_info", title: "Package details",
             description: "Version, description, homepage, dependencies, caveats, whether it needs the administrator password, and the installed copy if any.",
             properties: ["name": ["type": "string"], "kind": kind], required: ["name"], readOnly: true) {
            ("info", pick($0, ["name": "name", "kind": "kind"]))
        },
        Tool(name: "trends", title: "Popular packages",
             description: "Most installed and rising Homebrew packages over the last 30 days.", readOnly: true) { _ in ("trends", [:]) },
        Tool(name: "list_services", title: "List services",
             description: "Formula services (brew services): state, ports they listen on, whether they start at login.",
             readOnly: true) { _ in ("services", [:]) },
        Tool(name: "control_service", title: "Control a service",
             description: "Starts, stops or restarts a service, or makes it start at login (login) or not (no-login).",
             properties: ["name": ["type": "string"],
                          "action": ["type": "string", "enum": ["start", "stop", "restart", "login", "no-login"]]],
             required: ["name", "action"]) { ("service", pick($0, ["name": "name", "action": "action"])) },
        Tool(name: "list_apps_to_hand_over", title: "Apps to hand over to Homebrew",
             description: "Apps installed without Homebrew that Homebrew could manage, with the matching cask(s).",
             readOnly: true) { _ in ("handover", [:]) },
        Tool(name: "hand_over_app", title: "Hand an app over to Homebrew",
             description: "Lets Homebrew manage an app installed by hand (replaced by Homebrew's copy if it is older). cask picks the edition when there are several. An open app is refused unless quit_app=true, which quits and relaunches it.",
             properties: ["app": ["type": "string", "description": "App name, path, bundle identifier or cask"],
                          "cask": ["type": "string"], "quit_app": ["type": "boolean"], "wait": wait],
             required: ["app"]) { ("handover", pick($0, ["app": "app", "cask": "cask", "quit_app": "quitApp", "wait": "wait"])) },
        Tool(name: "maintenance", title: "Maintenance",
             description: "cleanup removes old versions (brew cleanup), autoremove removes unused dependencies, doctor checks the Homebrew installation.",
             properties: ["task": ["type": "string", "enum": ["cleanup", "autoremove", "doctor"]], "wait": wait],
             required: ["task"]) { arguments in
            let task = arguments["task"] as? String ?? "doctor"
            return (["cleanup", "autoremove", "doctor"].contains(task) ? task : "doctor", pick(arguments, ["wait": "wait"]))
        },
        Tool(name: "read_log", title: "Read the log",
             description: "Latest lines of Brasseur's log (operations and brew output).",
             properties: ["lines": ["type": "integer", "minimum": 1]], readOnly: true) { ("log", pick($0, ["lines": "lines"])) },
        Tool(name: "cancel_operations", title: "Stop operations",
             description: "Stops the operation in progress and empties the queue.") { _ in ("cancel", [:]) },
        Tool(name: "get_settings", title: "Settings",
             description: "Brasseur's settings.", readOnly: true) { _ in ("settings", [:]) },
        Tool(name: "change_setting", title: "Change a setting",
             description: "Changes one setting. autoCheck, autoUpgrade, downloadAhead, quitAndRelaunch, restartServices, notifyNewUpdates, showInDock, openWindowAtLaunch, launchAtLogin, amberMug: true or false. checkInterval: 4, 24 or 168 (hours). releaseDelay: 0, 24 or 72 (hours). badgeColor: red, amber or monochrome.",
             properties: ["key": ["type": "string"], "value": ["type": ["string", "boolean", "integer"]]],
             required: ["key", "value"]) { ("settings", pick($0, ["key": "key", "value": "value"])) },
        Tool(name: "export_app_list", title: "Export the app list",
             description: "Writes the installed apps and formulae as a Brewfile, to an absolute path.",
             properties: ["path": ["type": "string"]], required: ["path"]) { ("export", pick($0, ["path": "path"])) },
        Tool(name: "import_app_list", title: "Install from an app list",
             description: "Installs what a Brewfile lists and this Mac lacks. Packages from third-party taps only with include_third_party=true.",
             properties: ["path": ["type": "string"], "include_third_party": ["type": "boolean"], "wait": wait],
             required: ["path"]) { ("import", pick($0, ["path": "path", "include_third_party": "includeThirdParty", "wait": "wait"])) },
    ]
}
