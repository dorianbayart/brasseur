import AppKit
import Foundation

/// Reçoit dans l'app ouverte les commandes de `brasseur` (Terminal) et de son serveur MCP : voir ControlSocket.
/// Elles passent par la même file et le même journal que les clics dans l'app, avec les mêmes règles
/// (délai avant mise à jour, apps ignorées, apps utilisées, mot de passe gardé 15 minutes).
final class ControlServer: @unchecked Sendable {
    static let shared = ControlServer()

    private let queue = DispatchQueue(label: "dev.0xdba.Brasseur.control")
    private var listenFD: Int32 = -1
    private var source: DispatchSourceRead?
    private var path = ""

    func start() {
        queue.async { self.open() }
    }

    /// À la fermeture de l'app : la socket disparaît, la prochaine commande relancera Brasseur.
    func stop() {
        queue.sync {
            source?.cancel()
            source = nil
            if listenFD >= 0 { close(listenFD); listenFD = -1 }
            if !path.isEmpty { unlink(path) }
        }
    }

    private func open() {
        path = ControlSocket.path
        guard var address = ControlSocket.address(path) else { return }
        unlink(path)
        let fd = ControlSocket.makeSocket()
        guard fd >= 0 else { return }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 16) == 0 else {
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptAll() }
        source.resume()
        self.source = source
    }

    private func acceptAll() {
        while listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else { return }
            var one: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            // Le dossier temporaire n'est ouvert qu'à l'utilisateur ; on vérifie quand même qui appelle.
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            DispatchQueue.global(qos: .userInitiated).async { self.serve(client) }
        }
    }

    private func serve(_ fd: Int32) {
        let connection = ControlConnection(fd: fd)
        guard let line = LineReader(fd: fd).next(),
              let request = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let command = request["command"] as? String else {
            connection.finish(["done": true, "ok": false, "error": "Invalid request"])
            return
        }
        let args = request["args"] as? [String: Any] ?? [:]
        Task { @MainActor in
            connection.finish(await ControlCommands.run(command, args, connection: connection))
        }
    }
}

/// Une commande en cours : ses lignes partent dans l'ordre, sur sa propre file.
final class ControlConnection: @unchecked Sendable {
    private let fd: Int32
    private let queue = DispatchQueue(label: "dev.0xdba.Brasseur.control.connection")
    private var gone = false

    init(fd: Int32) { self.fd = fd }

    func send(_ object: [String: Any]) {
        let data = ControlSocket.encode(object)
        queue.async {
            // Commande interrompue (Ctrl-C) : l'opération continue dans l'app, on n'écrit plus.
            if !self.gone, !ControlSocket.write(self.fd, data) { self.gone = true }
        }
    }

    func finish(_ object: [String: Any]) {
        send(object)
        queue.async { close(self.fd) }
    }
}

// MARK: - Commandes

@MainActor
enum ControlCommands {
    struct Failure: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    struct Reply {
        var ok = true
        var result: Any = [String: Any]()
        var text: [String] = []
    }

    private static var model: AppModel { AppModel.shared }

    /// Commandes qui n'ont pas besoin de la liste des paquets installés.
    private static let withoutPackages: Set<String> = ["version", "log", "cancel", "settings", "search", "info", "trends", "services", "service", "export"]

    static func run(_ command: String, _ args: [String: Any], connection: ControlConnection) async -> [String: Any] {
        var errors: [String] = []
        var log: [[String: Any]] = []
        let listener = LogStore.shared.listen { line in
            let entry: [String: Any] = ["kind": kindName(line.kind), "text": line.text]
            if line.kind == .error { errors.append(line.text) }
            if log.count < 500 { log.append(entry) }
            connection.send(["log": entry])
        }
        defer { LogStore.shared.stopListening(listener) }
        do {
            if !withoutPackages.contains(command) { try await waitUntilLoaded() }
            var reply = try await perform(command, args)
            if !errors.isEmpty { reply.ok = false }
            return ["done": true, "ok": reply.ok, "result": reply.result, "text": reply.text.joined(separator: "\n"),
                    "errors": errors, "log": log]
        } catch let failure as Failure {
            return ["done": true, "ok": false, "error": failure.message, "errors": errors, "log": log]
        } catch {
            return ["done": true, "ok": false, "error": error.localizedDescription, "errors": errors, "log": log]
        }
    }

    private static func perform(_ command: String, _ args: [String: Any]) async throws -> Reply {
        switch command {
        case "version": return Reply(result: ["version": AppDelegate.version], text: ["Brasseur \(AppDelegate.version)"])
        case "status": return status()
        case "list": return try list(args)
        case "check": return await check(args)
        case "upgrade": return try await upgrade(args)
        case "install": return try await install(args)
        case "uninstall": return try await uninstall(args)
        case "ignore": return try ignore(args, true)
        case "unignore": return try ignore(args, false)
        case "search": return try await search(args)
        case "info": return try await info(args)
        case "trends": return try await trends()
        case "services": return await services()
        case "service": return try await service(args)
        case "handover": return try await handover(args)
        case "cleanup", "autoremove", "doctor": return await maintenance(command, args)
        case "log": return readLog(args)
        case "cancel":
            model.cancelAll()
            return Reply(text: [tr("Opérations arrêtées.")])
        case "settings": return try settings(args)
        case "export": return try await export(args)
        case "import": return try await importList(args)
        default: throw Failure(tr("Commande inconnue : %@", command))
        }
    }

    // MARK: Outils

    private static func waitUntilLoaded() async throws {
        let deadline = Date().addingTimeInterval(180)
        while !model.loaded {
            if let error = model.loadError { throw Failure(error) }
            guard Date() < deadline else { throw Failure(tr("Brasseur n'a pas fini de lire les paquets installés.")) }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private static func kindName(_ kind: LogLine.Kind) -> String {
        switch kind {
        case .section: return "section"
        case .output: return "output"
        case .info: return "info"
        case .success: return "success"
        case .error: return "error"
        }
    }

    private static func string(_ args: [String: Any], _ key: String) -> String? {
        guard let value = args[key] as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func required(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = string(args, key) else { throw Failure(tr("Il manque « %@ ».", key)) }
        return value
    }

    private static func bool(_ args: [String: Any], _ key: String, _ fallback: Bool = false) -> Bool {
        switch args[key] {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["true", "yes", "on", "1", "oui"].contains(s.lowercased())
        default: return fallback
        }
    }

    private static func kind(_ args: [String: Any]) throws -> PackageKind? {
        guard let raw = string(args, "kind") else { return nil }
        guard let kind = PackageKind(rawValue: raw.lowercased()) else {
            throw Failure(tr("Type inconnu : %@ (formula ou cask).", raw))
        }
        return kind
    }

    private static func iso(_ date: Date) -> String { date.ISO8601Format() }

    /// Un paquet installé, par son nom, son nom complet (auteur/depot/nom) ou le nom de l'app.
    private static func package(_ name: String, kind: PackageKind?) throws -> BrewPackage {
        let wanted = name.lowercased()
        let candidates = model.packages.filter { kind == nil || $0.kind == kind }
        var matches = candidates.filter { $0.name.lowercased() == wanted || $0.fullName?.lowercased() == wanted || $0.id == wanted }
        if matches.isEmpty { matches = candidates.filter { $0.title.lowercased() == wanted } }
        if matches.count > 1 {
            throw Failure(tr("« %@ » est à la fois une app et une formule : précisez --cask ou --formula.", name))
        }
        guard let p = matches.first else { throw Failure(tr("%@ n'est pas installé.", name)) }
        return p
    }

    private static func describe(_ p: BrewPackage) -> [String: Any] {
        var d: [String: Any] = [
            "name": p.name, "kind": p.kind.rawValue, "title": p.title, "installedVersion": p.installedVersion,
            "outdated": p.outdated, "pinned": p.pinned, "ignored": model.isIgnored(p), "inUse": p.inUse,
            "needsAdmin": p.needsAdmin, "autoUpdates": p.autoUpdates,
        ]
        if p.outdated { d["latestVersion"] = p.latestVersion }
        if p.inUse { d["usage"] = p.usageDescription }
        if let wait = model.waits[p.id] { d["waitingUntil"] = iso(wait.end) }
        if let cause = model.heldPackages[p.id] { d["waitingFor"] = cause.name }
        if let tap = p.tap { d["tap"] = tap }
        if !p.desc.isEmpty { d["description"] = p.desc }
        if let homepage = p.homepage { d["homepage"] = homepage }
        if p.isDependency { d["dependency"] = true }
        if p.deprecated { d["deprecated"] = true }
        if let service = p.serviceStatus { d["service"] = service }
        return d
    }

    /// « Firefox  120.0 → 121.0 (utilisé : …) »
    private static func line(_ p: BrewPackage) -> String {
        var text = "  " + p.title + "  " + (p.outdated ? p.versionChange : p.installedVersion)
        if p.title != p.name { text += "  [\(p.name)]" }
        if p.inUse { text += "  (" + p.usageDescription + ")" }
        if let wait = model.waits[p.id] { text += "  " + tr("attend jusqu'au %@", exactDate(wait.end)) }
        if let cause = model.heldPackages[p.id] { text += "  " + tr("attend %@", cause.title) }
        return text
    }

    // MARK: État et liste

    private static func status() -> Reply {
        let pending = model.pendingPackages
        let waiting = model.waitingPackages
        var result: [String: Any] = [
            "version": AppDelegate.version,
            "online": model.isOnline,
            "busy": model.isBusy,
            "queue": model.pendingTasks,
            "pending": pending.map(describe),
            "waiting": waiting.map(describe),
            "failed": model.failedPackages.map(\.name),
            "ignored": model.outdatedPackages.filter(model.isIgnored).map(\.name),
            "autoUpgrade": model.autoUpgrade,
            "releaseDelayHours": model.releaseDelay.rawValue,
        ]
        if let task = model.currentTask { result["currentTask"] = task }
        if let check = model.lastCheck { result["lastCheck"] = iso(check) }
        if let error = model.lastCheckError { result["lastCheckError"] = error }

        var text: [String] = []
        text.append(pending.isEmpty ? model.nothingToInstallTitle
                                    : trn(pending.count, "%d mise à jour à installer :", "%d mises à jour à installer :"))
        text += pending.map(line)
        if !waiting.isEmpty {
            text.append(trn(waiting.count, "%d app attend la fin du délai :", "%d apps attendent la fin du délai :"))
            text += waiting.map(line)
        }
        if !model.isOnline { text.append(tr("Hors ligne.")) }
        if let task = model.currentTask { text.append(tr("En cours : %@", task)) }
        if !model.pendingTasks.isEmpty { text.append(tr("En attente : %@", model.pendingTasks.joined(separator: ", "))) }
        if let check = model.lastCheck { text.append(tr("Dernière vérification : %@", exactDate(check))) }
        return Reply(result: result, text: text)
    }

    private static func list(_ args: [String: Any]) throws -> Reply {
        let kind = try kind(args)
        let outdated = bool(args, "outdated")
        let list = model.packages
            .filter { (kind == nil || $0.kind == kind) && (!outdated || $0.outdated) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var text = list.map(line)
        if text.isEmpty { text = [outdated ? tr("Tout est à jour") : tr("Aucun paquet.")] }
        return Reply(result: ["packages": list.map(describe)], text: text)
    }

    private static func check(_ args: [String: Any]) async -> Reply {
        model.checkForUpdates()
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        return status()
    }

    private static func queued() -> Reply {
        Reply(result: ["queued": true], text: [tr("Mis en file : suivez l'avancement avec « brasseur status » ou dans le journal de Brasseur.")])
    }

    // MARK: Mettre à jour

    private static func upgrade(_ args: [String: Any]) async throws -> Reply {
        let names = (args["names"] as? [String] ?? []).filter { !$0.isEmpty }
        let all = bool(args, "all")
        let quitApps = bool(args, "quitApps")
        guard all || !names.isEmpty else { throw Failure(tr("Nommez les paquets à mettre à jour, ou demandez --all.")) }
        model.refreshUsage()

        var targets: [BrewPackage] = []
        var text: [String] = []
        if all {
            targets = model.pendingPackages
        } else {
            for name in names {
                let p = try package(name, kind: nil)
                if p.outdated { targets.append(p) } else { text.append(tr("%@ est déjà à jour.", p.title)) }
            }
        }
        let pinned = targets.filter(\.pinned)
        if !pinned.isEmpty {
            text.append(tr("Épinglés, donc pas mis à jour : %@", pinned.map(\.title).joined(separator: ", ")))
            targets.removeAll(where: \.pinned)
        }
        guard !targets.isEmpty else {
            if text.isEmpty { text.append(model.nothingToInstallTitle) }
            return Reply(result: ["upgraded": [String](), "failed": [String](), "skippedInUse": [String]()], text: text)
        }

        let ids = Set(targets.map(\.id))
        let selection: AppModel.UpgradeSelection = all ? (quitApps ? .all : .allExceptInUse)
                                                       : (quitApps ? .ids(ids) : .idsExceptInUse(ids))
        let approved = quitApps ? Set(model.inUseImpact(of: selection).affected.map(\.id)) : []
        let skipped = quitApps ? [] : targets.filter(\.inUse)
        // Mises à jour maintenant, elles en casseraient une autre : elles attendent, ce n'est pas un échec.
        let held = model.held(by: selection)
        let waiting = targets.filter { held[$0.id] != nil && (quitApps || !$0.inUse) }
        let before = Dictionary(targets.map { ($0.id, $0.installedVersion) }, uniquingKeysWith: { a, _ in a })

        let queuedUp = await model.requestUpgrade(selection, approvedInUse: approved, label: nil)
        if !skipped.isEmpty {
            text.append(tr("Pas mis à jour, car utilisés en ce moment (ajoutez --quit-apps pour les fermer puis les relancer) : %@",
                           skipped.map(\.title).joined(separator: ", ")))
        }
        text += model.heldDescriptions(held, among: ids)
        let untouched = skipped.count + waiting.count
        guard queuedUp else {
            if untouched < targets.count { text.append(tr("Mise à jour annulée.")) }
            return Reply(ok: untouched == targets.count,
                         result: ["upgraded": [String](), "failed": [String](), "skippedInUse": skipped.map(\.name),
                                  "waitingForOthers": waiting.map(\.name)], text: text)
        }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()

        let skippedIDs = Set((skipped + waiting).map(\.id))
        var upgraded: [BrewPackage] = []
        var failed: [BrewPackage] = []
        var later: [BrewPackage] = []
        for target in targets where !skippedIDs.contains(target.id) {
            if model.isSelf(target) { later.append(target); continue }
            let now = model.packages.first { $0.id == target.id }
            if now == nil || now?.outdated == false || now?.installedVersion != before[target.id] { upgraded.append(target) }
            else { failed.append(target) }
        }
        if !upgraded.isEmpty { text.append(tr("Mis à jour : %@", upgraded.map(\.title).joined(separator: ", "))) }
        if !failed.isEmpty { text.append(tr("Pas mis à jour : %@ (le journal dit pourquoi).", failed.map(\.title).joined(separator: ", "))) }
        if !later.isEmpty { text.append(tr("Brasseur se met à jour une fois fermé, puis se relance.")) }
        return Reply(ok: failed.isEmpty,
                     result: ["upgraded": upgraded.map(\.name), "failed": failed.map(\.name), "skippedInUse": skipped.map(\.name),
                              "waitingForOthers": waiting.map(\.name)],
                     text: text)
    }

    // MARK: Installer, désinstaller, ignorer

    /// Le type du paquet : celui demandé, sinon celui que brew connaît (erreur si les deux existent).
    private static func resolve(_ name: String, kind: PackageKind?) async throws -> PackageDetails {
        if let kind {
            guard let details = await model.details(kind, name) else { throw Failure(tr("Homebrew ne connaît pas %@.", name)) }
            return details
        }
        async let cask = model.details(.cask, name)
        async let formula = model.details(.formula, name)
        let (c, f) = await (cask, formula)
        if c != nil, f != nil {
            throw Failure(tr("« %@ » est à la fois une app et une formule : précisez --cask ou --formula.", name))
        }
        guard let found = c ?? f else {
            throw Failure(tr("Homebrew ne connaît pas %@ : essayez « brasseur search %@ ».", name, name))
        }
        return found
    }

    private static func shortName(_ name: String) -> String { (name as NSString).lastPathComponent }

    /// Une formule n'a pas de nom d'affichage : son nom.
    private static func title(_ details: PackageDetails) -> String { details.displayName.isEmpty ? details.name : details.displayName }

    private static func install(_ args: [String: Any]) async throws -> Reply {
        let name = try required(args, "name")
        let details = try await resolve(name, kind: try kind(args))
        if model.isInstalled(details.kind, shortName(name)) {
            return Reply(result: ["installed": true, "kind": details.kind.rawValue], text: [tr("%@ est déjà installé.", title(details))])
        }
        if details.disabled { throw Failure(tr("%@ a été retiré de Homebrew : il ne s'installe plus.", title(details))) }
        guard await model.requestInstall(details.kind, name, needsAdmin: details.needsAdmin) else {
            return Reply(ok: false, result: ["installed": false], text: [tr("Installation annulée.")])
        }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        let installed = model.isInstalled(details.kind, shortName(name))
        var result: [String: Any] = ["installed": installed, "kind": details.kind.rawValue, "version": details.version]
        if let caveats = details.caveats, !caveats.isEmpty { result["caveats"] = caveats }
        var text = [installed ? tr("%@ est installé.", title(details)) : tr("L'installation de %@ a échoué.", title(details))]
        if installed, let caveats = details.caveats, !caveats.isEmpty { text.append(caveats) }
        return Reply(ok: installed, result: result, text: text)
    }

    private static func uninstall(_ args: [String: Any]) async throws -> Reply {
        let p = try package(try required(args, "name"), kind: try kind(args))
        if model.isSelf(p) { throw Failure(tr("Brasseur ne se désinstalle pas lui-même : utilisez « brew uninstall brasseur ».")) }
        guard await model.requestUninstall(p, zap: bool(args, "zap")) else {
            return Reply(ok: false, result: ["uninstalled": false], text: [tr("Désinstallation annulée.")])
        }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        let gone = !model.isInstalled(p.kind, p.name)
        return Reply(ok: gone, result: ["uninstalled": gone],
                     text: [gone ? tr("%@ est désinstallé.", p.title) : tr("La désinstallation de %@ a échoué.", p.title)])
    }

    private static func ignore(_ args: [String: Any], _ value: Bool) throws -> Reply {
        let p = try package(try required(args, "name"), kind: try kind(args))
        model.setIgnored(p, value)
        return Reply(result: ["name": p.name, "ignored": value],
                     text: [value ? tr("Les mises à jour de %@ sont ignorées.", p.title) : tr("Les mises à jour de %@ ne sont plus ignorées.", p.title)])
    }

    // MARK: Chercher

    private static func search(_ args: [String: Any]) async throws -> Reply {
        let query = try required(args, "query")
        switch await model.search(query) {
        case .failure(let error): throw Failure(error.localizedDescription)
        case .success(let results):
            let list: [[String: Any]] = results.map { r in
                var d: [String: Any] = ["name": r.name, "kind": r.kind.rawValue, "installed": model.isInstalled(r.kind, shortName(r.name))]
                if !r.displayName.isEmpty, r.displayName != r.name { d["title"] = r.displayName }
                if !r.desc.isEmpty { d["description"] = r.desc }
                return d
            }
            let text = results.isEmpty ? [tr("Aucun résultat.")] : results.map { r in
                var s = "  \(r.name) (\(r.kind.rawValue))"
                if model.isInstalled(r.kind, shortName(r.name)) { s += " ✓" }
                if !r.desc.isEmpty { s += "  " + r.desc }
                return s
            }
            return Reply(result: ["results": list], text: text)
        }
    }

    private static func info(_ args: [String: Any]) async throws -> Reply {
        let name = try required(args, "name")
        let details = try await resolve(name, kind: try kind(args))
        var result: [String: Any] = [
            "name": details.name, "kind": details.kind.rawValue, "title": title(details), "version": details.version,
            "description": details.desc, "dependencies": details.dependencies, "deprecated": details.deprecated,
            "disabled": details.disabled, "autoUpdates": details.autoUpdates, "needsAdmin": details.needsAdmin,
        ]
        if let homepage = details.homepage { result["homepage"] = homepage }
        if let caveats = details.caveats, !caveats.isEmpty { result["caveats"] = caveats }
        var text = ["\(title(details)) \(details.version) (\(details.kind.rawValue))"]
        if !details.desc.isEmpty { text.append(details.desc) }
        if let homepage = details.homepage { text.append(homepage) }
        if let installed = model.installedPackage(details.kind, shortName(name)) {
            result["installed"] = describe(installed)
            text.append(tr("Installé : %@", installed.installedVersion) + (installed.inUse ? "  (" + installed.usageDescription + ")" : ""))
        } else {
            text.append(tr("Pas installé."))
        }
        if !details.dependencies.isEmpty { text.append(tr("Dépendances : %@", details.dependencies.joined(separator: ", "))) }
        if details.needsAdmin { text.append(tr("Demande le mot de passe administrateur.")) }
        if let caveats = details.caveats, !caveats.isEmpty { text.append(caveats) }
        return Reply(result: result, text: text)
    }

    private static func trends() async throws -> Reply {
        guard let trends = await model.trends() else { throw Failure(tr("Les statistiques de Homebrew ne sont pas disponibles.")) }
        func items(_ list: [TrendItem]) -> [[String: Any]] {
            list.prefix(30).map { ["name": $0.name, "kind": $0.kind.rawValue, "installs30d": $0.installs,
                                   "installed": model.isInstalled($0.kind, $0.name)] }
        }
        var text = [tr("Les plus installées :")]
        text += trends.popular.prefix(15).map { "  \($0.name) (\($0.kind.rawValue))" }
        text.append(tr("En hausse :"))
        text += trends.rising.prefix(15).map { "  \($0.name) (\($0.kind.rawValue))" }
        return Reply(result: ["popular": items(trends.popular), "rising": items(trends.rising)], text: text)
    }

    // MARK: Services

    private static func describe(_ s: BrewService) -> [String: Any] {
        var d: [String: Any] = ["name": s.name, "state": stateName(s.state), "running": s.isRunning, "loaded": s.loaded,
                                "launchAtLogin": s.registered, "system": s.system,
                                "ports": s.ports.map { ["port": $0.number, "localOnly": $0.localOnly] }]
        if !s.portsKnown { d["ports"] = nil; d["portsKnown"] = false }   // pas de liste vide trompeuse
        if let pid = s.pid { d["pid"] = Int(pid) }
        if case .failed(let code) = s.state, let code { d["exitCode"] = code }
        if !s.logFiles.isEmpty { d["logFiles"] = s.logFiles }
        return d
    }

    private static func stateName(_ state: BrewService.State) -> String {
        switch state {
        case .running: return "running"
        case .stopped: return "stopped"
        case .onDemand: return "onDemand"
        case .scheduled: return "scheduled"
        case .failed: return "failed"
        case .unknown: return "unknown"
        }
    }

    private static func line(_ s: BrewService) -> String {
        var text = "  \(s.name)  \(s.stateLabel)"
        if !s.portsKnown { text += "  " + tr("ports inconnus") }
        if !s.ports.isEmpty { text += "  " + tr("ports %@", s.ports.map { String($0.number) }.joined(separator: ", ")) }
        if s.registered { text += "  " + (s.system ? tr("(au démarrage du Mac)") : tr("(à l'ouverture de session)")) }
        return text
    }

    private static func services() async -> Reply {
        let services = ServicesModel.shared
        await services.reloadNow()
        let list = services.services
        return Reply(result: ["services": list.map(describe)], text: list.isEmpty ? [tr("Aucun service.")] : list.map(line))
    }

    private static func service(_ args: [String: Any]) async throws -> Reply {
        let name = try required(args, "name")
        let actionName = try required(args, "action").lowercased()
        let actions: [String: ServiceAction] = ["start": .start, "stop": .stop, "restart": .restart,
                                                "login": .launchAtLogin, "no-login": .noLaunchAtLogin, "nologin": .noLaunchAtLogin]
        guard let action = actions[actionName] else {
            throw Failure(tr("Action inconnue : %@ (start, stop, restart, login ou no-login).", actionName))
        }
        let services = ServicesModel.shared
        await services.reloadNow()
        guard let service = services.service(name) else { throw Failure(tr("Aucun service ne s'appelle %@.", name)) }
        if services.isLocked(service) { throw Failure(tr("%@ est en cours de mise à jour : réessayez ensuite.", name)) }
        let done = await services.run(action, on: service)
        await services.reloadNow()
        let now = services.service(name)
        var text = [now.map(line) ?? name]
        if !done { text.insert(tr("%@ : échec.", action.title(service)), at: 0) }
        return Reply(ok: done, result: now.map(describe) ?? ["name": name], text: text)
    }

    // MARK: Confier des apps à Homebrew

    private static func describe(_ app: HandoverApp) -> [String: Any] {
        var d: [String: Any] = ["title": app.title, "path": app.path, "bundleID": app.bundleID, "open": app.isOpen,
                                "needsPassword": app.needsPassword,
                                "casks": app.casks.map { ["token": $0.token, "version": $0.version, "autoUpdates": $0.autoUpdates,
                                                          "needsAdmin": $0.needsAdmin, "description": $0.desc] }]
        if let version = app.version { d["version"] = version }
        return d
    }

    private static func handover(_ args: [String: Any]) async throws -> Reply {
        let apps = await model.handoverAppsNow()
        guard let wanted = string(args, "app")?.lowercased() else {
            let text = apps.isEmpty ? [tr("Aucune app à confier à Homebrew.")] : apps.map { app in
                "  \(app.title)  \(app.version ?? "?")  → " + app.casks.map(\.token).joined(separator: ", ") + (app.isOpen ? "  " + tr("(ouverte)") : "")
            }
            return Reply(result: ["apps": apps.map(describe)], text: text)
        }
        guard let app = apps.first(where: { $0.title.lowercased() == wanted || $0.path.lowercased() == wanted
                                             || $0.bundleID.lowercased() == wanted || $0.casks.contains { $0.token == wanted } }) else {
            throw Failure(tr("%@ n'est pas dans les apps à confier : « brasseur handover » les liste.", wanted))
        }
        let cask: CatalogCask
        if let token = string(args, "cask") {
            guard let match = app.casks.first(where: { $0.token == token }) else {
                throw Failure(tr("Éditions possibles de %@ : %@", app.title, app.casks.map(\.token).joined(separator: ", ")))
            }
            cask = match
        } else if app.casks.count == 1 {
            cask = app.casks[0]
        } else {
            throw Failure(tr("Plusieurs éditions de %@ : choisissez avec --edition (%@).", app.title, app.casks.map(\.token).joined(separator: ", ")))
        }
        let quitApp = bool(args, "quitApp")
        if app.isOpen, !quitApp {
            throw Failure(tr("%@ est ouverte : fermez-la, ou ajoutez --quit-app pour que Brasseur la ferme puis la relance.", app.title))
        }
        guard await model.requestHandover([HandoverRequest(app: app, cask: cask)], approvedToClose: quitApp ? [app.id] : []) else {
            return Reply(ok: false, text: [tr("Annulé.")])
        }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        let done = model.isInstalled(.cask, cask.token)
        return Reply(ok: done, result: ["handedOver": done, "cask": cask.token],
                     text: [done ? tr("%@ est maintenant géré par Homebrew (%@).", app.title, cask.token)
                                 : tr("%@ n'a pas pu être confié à Homebrew.", app.title)])
    }

    // MARK: Entretien, journal

    private static func maintenance(_ command: String, _ args: [String: Any]) async -> Reply {
        switch command {
        case "cleanup": model.cleanup()
        case "autoremove": model.autoremove()
        default: model.doctor()
        }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        return Reply()
    }

    private static func readLog(_ args: [String: Any]) -> Reply {
        let count = (args["lines"] as? Int) ?? Int(string(args, "lines") ?? "") ?? 50
        let lines = LogStore.shared.lines.suffix(max(1, count))
        return Reply(result: ["lines": lines.map { ["date": iso($0.date), "kind": kindName($0.kind), "text": $0.text] }],
                     text: lines.map { ($0.kind == .section ? "==> " : "") + $0.text })
    }

    // MARK: Réglages

    private static func settingsValues() -> [String: Any] {
        [
            "autoCheck": model.autoCheck,
            "checkInterval": model.checkInterval.rawValue,
            "autoUpgrade": model.autoUpgrade,
            "releaseDelay": model.releaseDelay.rawValue,
            "downloadAhead": model.downloadAhead,
            "quitAndRelaunch": model.quitAndRelaunch,
            "restartServices": model.restartServices,
            "notifyNewUpdates": model.notifyNewUpdates,
            "showInDock": model.showInDock,
            "openWindowAtLaunch": model.openWindowAtLaunch,
            "launchAtLogin": model.launchAtLogin,
            "amberMug": model.amberMug,
            "badgeColor": model.badgeColor.rawValue,
        ]
    }

    /// Valeurs permises, pour l'aide et les messages d'erreur.
    static let settingsHelp: [(key: String, values: String)] = [
        ("autoCheck", "true | false"),
        ("checkInterval", "4 | 24 | 168 (hours)"),
        ("autoUpgrade", "true | false"),
        ("releaseDelay", "0 | 24 | 72 (hours)"),
        ("downloadAhead", "true | false"),
        ("quitAndRelaunch", "true | false"),
        ("restartServices", "true | false"),
        ("notifyNewUpdates", "true | false"),
        ("showInDock", "true | false"),
        ("openWindowAtLaunch", "true | false"),
        ("launchAtLogin", "true | false"),
        ("amberMug", "true | false"),
        ("badgeColor", "red | amber | monochrome"),
    ]

    private static func settings(_ args: [String: Any]) throws -> Reply {
        if let key = string(args, "key") {
            guard args["value"] != nil else { throw Failure(tr("Il manque la valeur de %@.", key)) }
            try set(key, args)
        }
        let values = settingsValues()
        return Reply(result: values, text: values.keys.sorted().map { "  \($0) = \(values[$0]!)" })
    }

    private static func set(_ key: String, _ args: [String: Any]) throws {
        let raw = args["value"]
        let text = (raw as? String)?.lowercased() ?? (raw as? NSNumber)?.stringValue ?? ""
        func flag() throws -> Bool {
            if let b = raw as? Bool { return b }
            switch text {
            case "true", "yes", "on", "1", "oui": return true
            case "false", "no", "off", "0", "non": return false
            default: throw Failure(tr("Valeur attendue pour %@ : true ou false.", key))
            }
        }
        func hours() -> Int? { (raw as? Int) ?? Int(text) }
        switch key {
        case "autoCheck": model.autoCheck = try flag()
        case "autoUpgrade": model.autoUpgrade = try flag()
        case "downloadAhead": model.downloadAhead = try flag()
        case "quitAndRelaunch": model.quitAndRelaunch = try flag()
        case "restartServices": model.restartServices = try flag()
        case "notifyNewUpdates": model.notifyNewUpdates = try flag()
        case "showInDock": model.showInDock = try flag()
        case "openWindowAtLaunch": model.openWindowAtLaunch = try flag()
        case "launchAtLogin": model.launchAtLogin = try flag()
        case "amberMug": model.amberMug = try flag()
        case "checkInterval":
            guard let value = hours().flatMap(CheckInterval.init(rawValue:)) else { throw Failure(tr("Valeur attendue pour %@ : 4, 24 ou 168.", key)) }
            model.checkInterval = value
        case "releaseDelay":
            guard let value = hours().flatMap(ReleaseDelay.init(rawValue:)) else { throw Failure(tr("Valeur attendue pour %@ : 0, 24 ou 72.", key)) }
            model.releaseDelay = value
        case "badgeColor":
            guard let value = BadgeColor(rawValue: text) else { throw Failure(tr("Valeur attendue pour %@ : red, amber ou monochrome.", key)) }
            model.badgeColor = value
        default:
            throw Failure(tr("Réglage inconnu : %@. Réglages : %@", key, settingsHelp.map(\.key).joined(separator: ", ")))
        }
    }

    // MARK: Liste d'apps

    private static func path(_ args: [String: Any]) throws -> URL {
        let raw = try required(args, "path")
        let expanded = (raw as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { throw Failure(tr("Donnez un chemin complet : %@", raw)) }
        return URL(fileURLWithPath: expanded)
    }

    private static func export(_ args: [String: Any]) async throws -> Reply {
        let url = try path(args)
        let done = await model.exportAppListNow(to: url)
        return Reply(ok: done, result: ["path": url.path], text: done ? [tr("Liste d'apps exportée : %@", url.path)] : [])
    }

    private static func importList(_ args: [String: Any]) async throws -> Reply {
        let url = try path(args)
        let list: AppList
        do { list = try AppList.read(url) } catch { throw Failure(tr("Cette liste n'a pas pu être lue : %@", error.localizedDescription)) }
        guard let comparison = await model.compare(list) else { throw Failure(tr("Homebrew n'a pas répondu.")) }
        let thirdParty = bool(args, "includeThirdParty")
        let items = comparison.missing.filter { $0.canInstall && (thirdParty || !$0.isThirdParty) }
        let leftOut = comparison.missing.filter { $0.canInstall && $0.isThirdParty && !thirdParty }
        var text: [String] = []
        if !leftOut.isEmpty {
            text.append(tr("Dépôts tiers, pas installés sans --include-third-party : %@", leftOut.map(\.entry.fullName).joined(separator: ", ")))
        }
        guard !items.isEmpty else {
            text.insert(tr("Rien à installer : tout ce que la liste propose est déjà là."), at: 0)
            return Reply(result: ["installed": [String](), "failed": [String](), "alreadyInstalled": comparison.installed], text: text)
        }
        guard await model.requestInstall(items) else { return Reply(ok: false, text: [tr("Installation annulée.")]) }
        guard bool(args, "wait", true) else { return queued() }
        await model.waitForQueue()
        let installed = items.filter { model.isInstalled($0.entry.kind, shortName($0.entry.fullName)) }
        let failed = items.filter { !model.isInstalled($0.entry.kind, shortName($0.entry.fullName)) }
        if !installed.isEmpty { text.insert(tr("Installés : %@", installed.map(\.title).joined(separator: ", ")), at: 0) }
        if !failed.isEmpty { text.append(tr("Pas installés : %@", failed.map(\.title).joined(separator: ", "))) }
        return Reply(ok: failed.isEmpty, result: ["installed": installed.map(\.entry.fullName), "failed": failed.map(\.entry.fullName),
                                                  "alreadyInstalled": comparison.installed], text: text)
    }
}
