import AppKit
import Foundation

/// Un service de formule (`brew services`) : ce qui tourne en arrière-plan, sur quels ports,
/// et s'il se lance à l'ouverture de session (ou au démarrage du Mac pour un service système).
struct BrewService: Identifiable, Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// Un processus tourne.
        case running
        /// Pas chargé dans launchd (ou chargé, terminé sans erreur).
        case stopped
        /// Chargé, sans processus : launchd le lancera quand un programme en aura besoin (dbus).
        case onDemand
        /// Lancé à intervalles réguliers, rien ne tourne en ce moment.
        case scheduled
        /// Arrêté sur une erreur.
        case failed(Int?)
        case unknown
    }

    let name: String
    var id: String { name }
    /// Étiquette launchd (sh.brew.syncthing).
    let label: String
    let state: State
    /// Chargé dans launchd : on peut l'arrêter ou le redémarrer. Sinon, on peut le démarrer.
    let loaded: Bool
    let pid: Int32?
    let exitCode: Int?
    /// Se lance à l'ouverture de session, ou au démarrage du Mac pour un service système.
    let registered: Bool
    /// Démarré avec sudo : il tourne dans le domaine système de launchd, et le piloter demande le mot de passe.
    let system: Bool
    /// Utilisateur qui le fait tourner, selon brew.
    let owner: String?
    /// État brut de brew (started, none…), celui que lit le reste de Brasseur.
    let brewStatus: String?
    /// Fichier launchd du service.
    let file: String?
    let command: String?
    let logPath: String?
    let errorLogPath: String?
    /// Ports TCP sur lesquels il attend des connexions (lui ou ses sous-processus).
    let ports: [ListeningPort]
    /// Faux quand macOS ne dit plus quels ports sont ouverts : la liste vide ne veut alors rien dire.
    var portsKnown = true

    var isRunning: Bool { state == .running }

    /// Journaux qui existent vraiment sur le disque (le même fichier pour la sortie et les erreurs, souvent).
    var logFiles: [String] {
        var files: [String] = []
        for path in [logPath, errorLogPath].compactMap({ $0 }) where !files.contains(path) {
            if FileManager.default.fileExists(atPath: path) { files.append(path) }
        }
        return files
    }

    var stateLabel: String {
        switch state {
        case .running: return tr("En marche")
        case .stopped: return tr("Arrêté")
        case .onDemand: return tr("À la demande")
        case .scheduled: return tr("Planifié")
        case .failed: return tr("En erreur")
        case .unknown: return tr("État inconnu")
        }
    }

    var stateHelp: String {
        switch state {
        case .running: return pid.map { tr("Tourne en ce moment (processus %@)", String($0)) } ?? tr("Tourne en ce moment")
        case .stopped: return tr("Ne tourne pas")
        case .onDemand: return tr("Prêt : macOS le lance quand un programme en a besoin")
        case .scheduled: return tr("Se lance à intervalles réguliers")
        case .failed(let code): return code.map { tr("S'est arrêté sur une erreur (code %d). Le journal dit pourquoi.", $0) }
            ?? tr("S'est arrêté sur une erreur. Le journal dit pourquoi.")
        case .unknown: return tr("brew ne sait pas dans quel état il est")
        }
    }

    /// « 8384, 22000 », ou vide.
    var portsText: String { ports.map { String($0.number) }.joined(separator: ", ") }

    static var portsUnknownHelp: String { tr("Impossible à vérifier sur cette version de macOS") }

    /// Ce que dit le menu sous le nom : « En marche · 8384, 22000 ».
    var summary: String {
        ports.isEmpty ? stateLabel : stateLabel + " · " + portsText
    }

    /// Libellé du réglage de lancement : à l'ouverture de session, ou au démarrage du Mac pour un service système.
    var launchSettingLabel: String {
        system ? tr("Lancer au démarrage du Mac") : tr("Lancer à l'ouverture de session")
    }
}

extension BrewService {
    /// Ce que l'on peut faire du lancement à l'ouverture de session (ou au démarrage du Mac).
    enum LaunchControl: Equatable {
        /// Rien : un service système arrêté et désinscrit n'est plus qu'un service ordinaire pour brew.
        case none
        /// brew n'inscrit un service qu'en le démarrant : « Démarrer et lancer à chaque ouverture de session ».
        case startAndLaunch
        /// Une case à cocher.
        case toggle(on: Bool)
    }

    var launchControl: LaunchControl {
        if !registered && !loaded { return system ? .none : .startAndLaunch }
        if system && !registered { return .none }
        return .toggle(on: registered)
    }

    /// Sous la case, dans le menu (pas d'info-bulle : elle cacherait le sous-menu) : ce que la cocher ou la
    /// décocher fait d'autre. Toujours présente, pour que la ligne garde sa hauteur quand l'état change.
    var launchNote: String {
        if system { return tr("Décocher l'arrête aussi") }
        switch launchControl {
        case .startAndLaunch: return tr("Cocher le démarre aussi")
        case .toggle(let on) where loaded: return on ? tr("Décocher redémarre le service") : tr("Cocher redémarre le service")
        default: return tr("Démarrera à la prochaine ouverture de session")
        }
    }

    /// Toutes les notes possibles : la ligne du menu prend d'emblée la largeur de la plus longue.
    static var launchNotes: [String] {
        [tr("Décocher l'arrête aussi"), tr("Cocher le démarre aussi"), tr("Décocher redémarre le service"),
         tr("Cocher redémarre le service"), tr("Démarrera à la prochaine ouverture de session")]
    }

    /// Info-bulle de la case.
    var launchHelp: String {
        if system {
            return tr("Décocher l'arrête aussi : brew ne laisse pas tourner un service système sans le lancer au démarrage du Mac.")
        }
        return loaded ? tr("Le service redémarre pour prendre en compte ce choix.") : tr("Se lance à chaque ouverture de session.")
    }
}

struct ListeningPort: Equatable, Hashable, Sendable {
    let number: Int
    /// Joignable seulement depuis ce Mac (127.0.0.1, ::1).
    let localOnly: Bool

    var help: String {
        // %@ et non %d : un numéro de port ne se groupe pas (« 8 384 » en français).
        localOnly ? tr("%@ : depuis ce Mac seulement", String(number)) : tr("%@ : depuis ce Mac et le réseau", String(number))
    }
}

/// Ce que l'on peut demander à un service.
enum ServiceAction: Sendable {
    case start, stop, restart, launchAtLogin, noLaunchAtLogin

    /// Commandes `brew services` à lancer, dans l'ordre. Le choix de lancement à l'ouverture de session
    /// est gardé : démarrer, arrêter et redémarrer n'y touchent pas.
    /// - start : `run` démarre sans inscrire, `start` démarre et inscrit (un service système ne sait que `start`).
    /// - stop : `--keep` laisse l'inscription en place.
    /// - restart : brew garde de lui-même l'inscription (ou son absence).
    /// - Lancement à l'ouverture de session : brew ne sait pas inscrire un service qui tourne sans l'arrêter,
    ///   d'où un arrêt puis un nouveau départ.
    func steps(for service: BrewService) -> [[String]] {
        let name = service.name
        switch self {
        case .start:
            return [[service.registered || service.system ? "start" : "run", name]]
        case .stop:
            return [service.registered ? ["stop", "--keep", name] : ["stop", name]]
        case .restart:
            return [["restart", name]]
        case .launchAtLogin:
            return service.loaded ? [["stop", name], ["start", name]] : [["start", name]]
        case .noLaunchAtLogin:
            // Un service système ne peut pas tourner sans être inscrit (brew refuse `run` en root) : il s'arrête.
            if service.system || !service.loaded { return [["stop", name]] }
            return [["stop", name], ["run", name]]
        }
    }

    /// Ligne du journal et de la demande de mot de passe.
    func title(_ service: BrewService) -> String {
        switch self {
        case .start: return tr("Démarrage du service %@", service.name)
        case .stop: return tr("Arrêt du service %@", service.name)
        case .restart: return tr("Redémarrage du service %@", service.name)
        case .launchAtLogin:
            return tr("Lancement de %@ à chaque ouverture de session", service.name)
        case .noLaunchAtLogin:
            return service.system ? tr("Arrêt de %@, qui ne se lancera plus au démarrage du Mac", service.name)
                                  : tr("%@ ne se lancera plus à l'ouverture de session", service.name)
        }
    }

    /// Ce qui s'affiche pendant l'opération.
    var progress: String {
        switch self {
        case .start: return tr("Démarrage…")
        case .stop: return tr("Arrêt…")
        case .restart, .launchAtLogin, .noLaunchAtLogin: return tr("Redémarrage…")
        }
    }
}

/// Les services, lus avec `brew services info`, launchctl (services système) et netstat (ports).
@MainActor
final class ServicesModel: ObservableObject {
    static let shared = ServicesModel()

    @Published private(set) var services: [BrewService] = []
    @Published private(set) var loaded = false
    /// Opération en cours, par service.
    @Published private(set) var busy: [String: ServiceAction] = [:]
    /// Service à montrer dans la section (« Afficher dans Brasseur » du menu).
    @Published var revealed: String?

    private var refreshing = false
    private var refreshAgain = false
    private var lastRefresh: Date?
    private var portsProblemLogged = false

    var runningCount: Int { services.filter(\.isRunning).count }

    func service(_ name: String) -> BrewService? { services.first { $0.name == name } }

    /// La formule est en cours de mise à jour ou attend son tour : on n'y touche pas.
    func isLocked(_ service: BrewService) -> Bool {
        busy[service.name] != nil || AppModel.shared.isActiveOrQueued(BrewPackage.makeID(.formula, service.name))
    }

    /// Relit l'état des services. Sans `force`, pas plus d'une fois toutes les 3 secondes
    /// (ouverture du menu, rafraîchissement de la section).
    func refresh(force: Bool = false, priority: BrewRunner.Priority = .utility) {
        if refreshing { refreshAgain = refreshAgain || force; return }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 3 { return }
        refreshing = true
        Task {
            await read(priority: priority)
            refreshing = false
            if refreshAgain {
                refreshAgain = false
                refresh(force: true)
            }
        }
    }

    private func read(priority: BrewRunner.Priority) async {
        guard let runner = AppModel.shared.runner else { return }
        let r = await runner.run(["services", "info", "--all", "--json"], timeout: 60, priority: priority)
        lastRefresh = Date()
        loaded = true
        // Sans aucun service, brew répond par une erreur (« Formula(e) missing ») : la liste est vide.
        guard r.ok || services.isEmpty else { return }
        let data = r.ok ? r.stdout : Data("[]".utf8)
        let list = await Task.detached(priority: .utility) { ServiceScanner.scan(json: data) }.value
        guard var list else { return }
        #if TOURNAGE
        list = Tournage.shared.retouche(list)
        #endif
        if !portsProblemLogged, list.contains(where: { !$0.portsKnown }) {
            portsProblemLogged = true
            AppModel.shared.appendLog(.info, tr("Brasseur n'arrive pas à lire les ports des services sur cette version de macOS. Le reste fonctionne normalement."))
        }
        if list != services { services = list }
        let has = !list.isEmpty
        if WindowState.shared.hasServices != has { WindowState.shared.hasServices = has }
        AppModel.shared.applyServiceStatus(list)
    }

    /// Lance l'action. Un service système demande d'abord le mot de passe administrateur.
    func perform(_ action: ServiceAction, on service: BrewService) {
        Task { await run(action, on: service) }
    }

    /// Lance l'action et attend qu'elle soit finie. Faux si elle n'a pas été faite ou a échoué.
    @discardableResult
    func run(_ action: ServiceAction, on service: BrewService) async -> Bool {
        guard !isLocked(service), let runner = AppModel.shared.runner else { return false }
        var password = BrewRunner.PasswordPolicy.denied
        if service.system {
            switch await AdminPasswordPrompt.ask(operations: [action.title(service)], allowSkip: false) {
            case .password(let secret): password = .provided(secret)
            case .skip, .cancel: return false
            }
        }
        guard busy[service.name] == nil else { return false }
        busy[service.name] = action
        let model = AppModel.shared
        model.appendLog(.section, action.title(service))
        var failure: CommandResult?
        for args in action.steps(for: service) {
            let r = await runner.run(["services"] + args, timeout: 120, password: password,
                                     asRoot: service.system, onLine: Self.logSink)
            if !r.ok { failure = r; break }
        }
        busy[service.name] = nil
        if let failure {
            model.fail(tr("%@ : échec. %@", action.title(service), failure.failureSummary))
        }
        refresh(force: true)
        // Un service qui démarre ouvre ses ports un peu après : on les relit.
        Task {
            try? await Task.sleep(for: .seconds(2))
            refresh(force: true)
        }
        return failure == nil
    }

    /// Relit l'état des services et attend la réponse (commande `brasseur services`).
    func reloadNow() async {
        while refreshing { try? await Task.sleep(for: .milliseconds(100)) }
        refreshing = true
        await read(priority: .utility)
        refreshing = false
    }

    private static let logSink: @Sendable (String, Bool) -> Void = { line, isError in
        Task { @MainActor in
            AppModel.shared.appendLog(isError && line.hasPrefix("Error") ? .error : .output, line)
        }
    }

    // MARK: Fichiers

    func openLog(_ service: BrewService) {
        guard let path = service.logFiles.first else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func showFile(_ service: BrewService) {
        guard let file = service.file, FileManager.default.fileExists(atPath: file) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)])
    }
}

/// Lecture de l'état réel des services, sans interface.
enum ServiceScanner {
    private struct InfoJSON: Decodable {
        let name: String
        let service_name: String?
        let running: Bool?
        let loaded: Bool?
        let schedulable: Bool?
        let pid: Int?
        let exit_code: Int?
        let user: String?
        let status: String?
        let file: String?
        let registered: Bool?
        let command: String?
        let log_path: String?
        let error_log_path: String?
    }

    /// - Parameter json: sortie de `brew services info --all --json`.
    /// - Returns: nil si brew a répondu dans un format inconnu.
    static func scan(json: Data) -> [BrewService]? {
        guard let infos = try? JSONDecoder().decode([InfoJSON].self, from: json) else { return nil }
        let listening = listeningPorts()
        return infos.map { info in
            var label = info.service_name ?? "sh.brew.\(info.name)"
            var loaded = info.loaded ?? false
            var pid = info.pid.flatMap { $0 > 0 ? Int32($0) : nil }
            var exitCode = info.exit_code
            var registered = info.registered ?? false
            var file = info.file
            var system = false
            var state = state(brew: info.status, exitCode: info.exit_code)

            // brew, lancé sans sudo, ne regarde que les services de l'utilisateur : un service démarré avec sudo
            // lui paraît arrêté. launchctl lit le domaine système sans mot de passe.
            if !loaded, let daemon = bootPlist(name: info.name, label: info.service_name) {
                system = true
                registered = true
                file = daemon.path
                label = daemon.label
                let launchd = systemState(label: daemon.label)
                loaded = launchd.loaded
                pid = launchd.pid
                exitCode = launchd.exitCode
                state = !loaded ? .stopped
                    : pid != nil ? .running
                    : exitCode.map { $0 == 0 ? (info.schedulable == true ? .scheduled : .stopped) : .failed($0) } ?? .onDemand
            }

            var ports = Set<ListeningPort>()
            if let pid, state == .running {
                for p in [pid] + ProcessScanner.descendants(of: pid) { ports.formUnion(listening?[p] ?? []) }
            }
            // Un même port ouvert en IPv4 et en IPv6 : joignable du réseau si l'un des deux l'est.
            let merged = Dictionary(grouping: ports, by: \.number).map { number, list in
                ListeningPort(number: number, localOnly: list.allSatisfy(\.localOnly))
            }.sorted { $0.number < $1.number }

            return BrewService(name: info.name, label: label, state: state, loaded: loaded,
                               pid: state == .running ? pid : nil, exitCode: exitCode,
                               registered: registered, system: system, owner: info.user, brewStatus: info.status,
                               file: file, command: info.command, logPath: info.log_path,
                               errorLogPath: info.error_log_path, ports: merged,
                               portsKnown: listening != nil || state != .running)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func state(brew status: String?, exitCode: Int?) -> BrewService.State {
        switch status {
        case "started": return .running
        case "none", "stopped": return .stopped
        case "scheduled": return .scheduled
        case "error": return .failed(exitCode)
        case "other": return .onDemand
        default: return .unknown
        }
    }

    /// Fichier du service dans /Library/LaunchDaemons (posé par `sudo brew services start`), et son étiquette.
    /// Les anciennes versions de Homebrew nommaient les services homebrew.mxcl.<formule>.
    private static func bootPlist(name: String, label: String?) -> (path: String, label: String)? {
        var labels = [label, "sh.brew.\(name)", "homebrew.mxcl.\(name)"].compactMap { $0 }
        labels = labels.enumerated().filter { labels.firstIndex(of: $0.element) == $0.offset }.map(\.element)
        for candidate in labels {
            let path = "/Library/LaunchDaemons/\(candidate).plist"
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let plistLabel = NSDictionary(contentsOfFile: path)?["Label"] as? String
            return (path, plistLabel ?? candidate)
        }
        return nil
    }

    /// État d'un service du domaine système, lu par `launchctl print` (sans mot de passe).
    static func systemState(label: String) -> (loaded: Bool, pid: Int32?, exitCode: Int?) {
        guard let output = run("/bin/launchctl", ["print", "system/\(label)"]) else { return (false, nil, nil) }
        var pid: Int32?
        var exitCode: Int?
        // Seulement les lignes du premier niveau (une tabulation) : les blocs imbriqués ont aussi des « state = ».
        for line in output.split(separator: "\n") where line.hasPrefix("\t") && !line.hasPrefix("\t\t") {
            let parts = line.dropFirst().split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            switch parts[0] {
            case "pid": pid = Int32(parts[1]).flatMap { $0 > 0 ? $0 : nil }
            case "last exit code": exitCode = Int(parts[1].prefix { $0 == "-" || $0.isNumber })
            default: break
            }
        }
        return (true, pid, exitCode)
    }

    /// Ports TCP en écoute, par processus, ceux de root compris, sans mot de passe (lsof ne voit que les processus
    /// de l'utilisateur). Jusqu'à macOS 26, `netstat -anv`. Depuis macOS 27, netstat lancé par une app ne liste
    /// plus aucune connexion, sans signaler d'erreur (depuis le Terminal, il marche) : nettop les donne encore.
    private static func readPorts() -> [Int32: Set<ListeningPort>] {
        if #unavailable(macOS 27) {
            let ports = run("/usr/sbin/netstat", ["-anv", "-p", "tcp"]).map(parseNetstat) ?? [:]
            if !ports.isEmpty { return ports }
        }
        return run("/usr/bin/nettop", ["-L", "1", "-m", "tcp", "-n", "-x", "-J", "state"]).map(parseNettop) ?? [:]
    }

    /// Les ports en écoute, ou nil si macOS ne les donne plus : une liste vide n'est crue qu'après vérification.
    static func listeningPorts() -> [Int32: Set<ListeningPort>]? {
        let ports = readPorts()
        return !ports.isEmpty || findsOwnPort(readPorts) ? ports : nil
    }

    /// Ouvre un port un instant, joignable de ce Mac seulement, et regarde si la lecture le retrouve.
    static func findsOwnPort(_ read: () -> [Int32: Set<ListeningPort>] = readPorts) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")   // port 0 : macOS en choisit un libre
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let opened = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, size) == 0 && listen(fd, 1) == 0 && getsockname(fd, $0, &size) == 0
            }
        }
        guard opened else { return false }
        let port = Int(UInt16(bigEndian: address.sin_port))
        return read()[getpid()]?.contains(ListeningPort(number: port, localOnly: true)) ?? false
    }

    /// « tcp4  0  0  127.0.0.1.8384  *.*  LISTEN  0  0  131072  131072  syncthing:21585  … »
    /// Le nom du processus peut contenir des espaces (« Google Drive:68930 »).
    static func parseNetstat(_ output: String) -> [Int32: Set<ListeningPort>] {
        var result: [Int32: Set<ListeningPort>] = [:]
        let pattern = #/^tcp\S*\s+\d+\s+\d+\s+(\S+)\s+\S+\s+LISTEN\s+\d+\s+\d+\s+\d+\s+\d+\s+.+?:(\d+)\s/#
        for line in output.split(separator: "\n") {
            guard let match = line.firstMatch(of: pattern), let pid = Int32(match.2) else { continue }
            let address = match.1
            guard let dot = address.lastIndex(of: "."), let port = Int(address[address.index(after: dot)...]) else { continue }
            result[pid, default: []].insert(ListeningPort(number: port, localOnly: isLocal(address[..<dot])))
        }
        return result
    }

    /// Une ligne par processus (« Google Drive.2568,, »), suivie de ses connexions :
    /// « tcp4 127.0.0.1:8384<->*:*,Listen, » ou, en IPv6, « tcp6 ::1.7679<->*.*,Listen, ».
    static func parseNettop(_ output: String) -> [Int32: Set<ListeningPort>] {
        var result: [Int32: Set<ListeningPort>] = [:]
        let process = #/\.(\d+),[^,]*,$/#
        let listening = #/^tcp\d*\s+(\S+)[.:](\d+)<->\S+,Listen,/#
        var pid: Int32?
        for line in output.split(separator: "\n") {
            if let match = line.firstMatch(of: listening) {
                guard let pid, let port = Int(match.2) else { continue }
                result[pid, default: []].insert(ListeningPort(number: port, localOnly: isLocal(match.1)))
            } else if !line.contains("<->") {
                pid = line.firstMatch(of: process).flatMap { Int32($0.1) }
            }
        }
        return result
    }

    /// Adresse joignable seulement depuis ce Mac.
    private static func isLocal(_ host: Substring) -> Bool {
        host.hasPrefix("127.") || host == "::1" || host == "localhost"
    }

    /// Lance un outil du système et rend sa sortie, ou nil s'il a échoué.
    private static func run(_ tool: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
