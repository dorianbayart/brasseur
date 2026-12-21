import Foundation

/// La commande `brasseur` : le même programme que l'app, lancé avec une commande en premier argument.
/// Elle confie le travail à l'app ouverte (voir ControlServer) et affiche le résultat.
enum CLI {
    static let commands: Set<String> = [
        "help", "version", "status", "list", "check", "upgrade", "install", "uninstall", "ignore", "unignore",
        "search", "info", "trends", "services", "service", "handover", "cleanup", "autoremove", "doctor",
        "log", "cancel", "settings", "export", "import", "mcp",
    ]

    static func isCommand(_ argument: String) -> Bool {
        commands.contains(argument) || ["-h", "--help", "--version"].contains(argument)
    }

    private struct Options {
        var positionals: [String] = []
        var flags: Set<String> = []
        var values: [String: String] = [:]

        func has(_ flag: String) -> Bool { flags.contains(flag) }
    }

    /// Options suivies d'une valeur.
    private static let valued: Set<String> = ["--lines", "--edition"]

    static func main(_ arguments: [String]) -> Never {
        var command = arguments[0]
        if command == "-h" || command == "--help" { command = "help" }
        if command == "--version" { command = "version" }

        var options = Options()
        var rest = arguments.dropFirst()
        while let argument = rest.first {
            rest = rest.dropFirst()
            if argument == "--" {
                options.positionals += rest
                break
            } else if valued.contains(argument) {
                guard let value = rest.first else { usage(tr("Il manque la valeur de %@.", argument)) }
                options.values[argument] = value
                rest = rest.dropFirst()
            } else if argument.hasPrefix("-"), argument.count > 1 {
                options.flags.insert(argument == "-v" ? "--verbose" : argument)
            } else {
                options.positionals.append(argument)
            }
        }

        switch command {
        case "help": print(help); exit(0)
        case "mcp": MCPServer.run()
        default: break
        }

        let requests: [(String, [String: Any])]
        do {
            requests = try build(command, options)
        } catch let error as Usage {
            usage(error.message)
        } catch {
            usage(error.localizedDescription)
        }

        var failed = false
        for (name, args) in requests {
            if !run(name, args, options) { failed = true }
        }
        exit(failed ? 1 : 0)
    }

    private struct Usage: Error { let message: String }

    private static func kind(_ options: Options) -> String? {
        if options.has("--cask") || options.has("--casks") { return "cask" }
        if options.has("--formula") || options.has("--formulae") { return "formula" }
        return nil
    }

    /// Chemin complet : un chemin relatif part du dossier courant du Terminal, pas de celui de l'app.
    private static func absolute(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return expanded }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(expanded).standardized.path
    }

    /// Une ou plusieurs requêtes (installer trois paquets : trois requêtes, l'une après l'autre).
    private static func build(_ command: String, _ o: Options) throws -> [(String, [String: Any])] {
        var args: [String: Any] = [:]
        if o.has("--no-wait") { args["wait"] = false }
        let first = o.positionals.first
        func need(_ what: String) throws -> String {
            guard let first else { throw Usage(message: tr("Il manque %@.", what)) }
            return first
        }
        switch command {
        case "version", "status", "trends", "services", "cancel", "check", "cleanup", "autoremove", "doctor":
            break
        case "list":
            args["kind"] = kind(o)
            args["outdated"] = o.has("--outdated")
        case "upgrade":
            args["names"] = o.positionals
            args["all"] = o.has("--all")
            args["quitApps"] = o.has("--quit-apps")
            if o.positionals.isEmpty && !o.has("--all") { throw Usage(message: tr("Nommez les paquets à mettre à jour, ou demandez --all.")) }
        case "install", "uninstall", "ignore", "unignore", "info":
            _ = try need(tr("le nom du paquet"))
            args["kind"] = kind(o)
            if command == "uninstall" { args["zap"] = o.has("--zap") }
            return o.positionals.map { name in
                var each = args
                each["name"] = name
                return (command, each)
            }
        case "search":
            args["query"] = o.positionals.joined(separator: " ")
            _ = try need(tr("le texte à chercher"))
        case "service":
            guard o.positionals.count == 2 else { throw Usage(message: tr("Usage : brasseur service <nom> start|stop|restart|login|no-login")) }
            args["name"] = o.positionals[0]
            args["action"] = o.positionals[1]
        case "handover":
            if !o.positionals.isEmpty { args["app"] = o.positionals.joined(separator: " ") }
            args["cask"] = o.values["--edition"]
            args["quitApp"] = o.has("--quit-app")
        case "log":
            args["lines"] = Int(o.values["--lines"] ?? "") ?? 50
        case "settings":
            if let key = first {
                guard o.positionals.count == 2 else { throw Usage(message: tr("Usage : brasseur settings [<réglage> <valeur>]")) }
                args["key"] = key
                args["value"] = o.positionals[1]
            }
        case "export":
            args["path"] = absolute(try need(tr("le fichier")))
        case "import":
            args["path"] = absolute(try need(tr("le fichier")))
            args["includeThirdParty"] = o.has("--include-third-party")
        default:
            throw Usage(message: tr("Commande inconnue : %@", command))
        }
        return [(command, args)]
    }

    /// Envoie une requête et affiche ce qu'elle produit. Faux si elle a échoué.
    private static func run(_ command: String, _ args: [String: Any], _ o: Options) -> Bool {
        let json = o.has("--json")
        // Les lignes de brew : avec --verbose, et toujours pour brew doctor, dont c'est tout le résultat.
        let showOutput = o.has("--verbose") || command == "doctor"
        let response: [String: Any]
        // Le résultat final ne répète pas une ligne que le journal vient d'afficher (« hello est installé. »).
        var shown = Set<String>()
        do {
            response = try ControlClient.send(command, args) { log in
                guard !json, let text = log["text"] as? String else { return }
                shown.insert(text)
                switch log["kind"] as? String {
                case "section": print("==> " + text)
                case "output": if showOutput { print(text) }
                case "error": FileHandle.standardError.write(Data((text + "\n").utf8))
                default: print(text)
                }
                fflush(stdout)
            }
        } catch let error as ControlClient.Unreachable {
            FileHandle.standardError.write(Data((error.message + "\n").utf8))
            exit(3)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(3)
        }
        let ok = response["ok"] as? Bool ?? false
        if json {
            var output = response
            output["log"] = nil
            output["text"] = nil
            output["done"] = nil
            let data = (try? JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
            print(String(decoding: data, as: UTF8.self))
            return ok
        }
        if let text = response["text"] as? String, !text.isEmpty {
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) where !shown.contains(String(line)) {
                print(line)
            }
        }
        if let error = response["error"] as? String {
            FileHandle.standardError.write(Data((error + "\n").utf8))
        }
        return ok
    }

    private static func usage(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n\n" + tr("Aide : brasseur help") + "\n").utf8))
        exit(2)
    }

    private static var help: String {
        L10n.isFrench ? """
        brasseur : piloter Brasseur depuis le Terminal. Les commandes passent par l'app (ouverte au besoin) :
        mêmes règles que dans l'app, même file d'opérations, même journal.

        État
          status                         mises à jour à installer, apps qui attendent la fin du délai, opérations en cours
          list [--casks|--formulae] [--outdated]
          check                          rechercher les mises à jour (brew update)
          log [--lines N]                dernières lignes du journal

        Mettre à jour, installer
          upgrade <nom>… | --all         sans les paquets utilisés en ce moment, sauf avec --quit-apps
                                         (les apps ouvertes sont fermées puis relancées)
          install <nom>… [--cask|--formula]
          uninstall <nom>… [--zap]       --zap efface aussi les réglages et les données de l'app
          ignore <nom> / unignore <nom>  ne plus proposer ses mises à jour, ou de nouveau
          search <texte>
          info <nom> [--cask|--formula]
          trends                         les plus installées et les paquets en hausse sur 30 jours

        Services
          services
          service <nom> start|stop|restart|login|no-login

        Apps installées sans Homebrew
          handover                       les apps que Homebrew pourrait gérer
          handover <app> [--edition <cask>] [--quit-app]

        Entretien
          cleanup | autoremove | doctor
          cancel                         arrêter l'opération en cours et vider la file

        Réglages et liste d'apps
          settings [<réglage> <valeur>]  sans argument : tous les réglages
          export <fichier>               liste d'apps au format Brewfile
          import <fichier> [--include-third-party]

        Pour Claude et les autres assistants
          mcp                            serveur MCP sur l'entrée et la sortie standard
                                         claude mcp add brasseur -- brasseur mcp

        Options : --json (résultat en JSON), -v (sortie de brew), --no-wait (rendre la main tout de suite)
        Le mot de passe administrateur se demande dans une fenêtre de Brasseur, comme depuis l'app.
        """ : """
        brasseur: drive Brasseur from the Terminal. Commands go through the app (opened if needed):
        same rules as in the app, same queue of operations, same log.

        Status
          status                         updates to install, apps waiting for the delay, operations in progress
          list [--casks|--formulae] [--outdated]
          check                          check for updates (brew update)
          log [--lines N]                latest lines of the log

        Update, install
          upgrade <name>… | --all        leaves out packages in use, unless --quit-apps
                                         (open apps are quit, then relaunched)
          install <name>… [--cask|--formula]
          uninstall <name>… [--zap]      --zap also removes the app's settings and data
          ignore <name> / unignore <name>
          search <text>
          info <name> [--cask|--formula]
          trends                         most installed and rising packages over 30 days

        Services
          services
          service <name> start|stop|restart|login|no-login

        Apps installed without Homebrew
          handover                       apps Homebrew could manage
          handover <app> [--edition <cask>] [--quit-app]

        Maintenance
          cleanup | autoremove | doctor
          cancel                         stop the current operation and empty the queue

        Settings and app list
          settings [<setting> <value>]   without arguments: all settings
          export <file>                  app list as a Brewfile
          import <file> [--include-third-party]

        For Claude and other assistants
          mcp                            MCP server on standard input and output
                                         claude mcp add brasseur -- brasseur mcp

        Options: --json (JSON result), -v (brew output), --no-wait (return right away)
        The administrator password is asked in a Brasseur window, as from the app.
        """
    }
}
