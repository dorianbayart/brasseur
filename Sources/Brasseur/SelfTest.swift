import AppKit
import Foundation

/// `Brasseur --selftest` : lit l'état réel de brew sans interface et affiche un résumé, puis quitte.
enum SelfTest {
    static func run() {
        if CommandLine.arguments.contains("--delay-test") { exit(ReleaseDelayTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--deps-test") { exit(DependentsTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--links-test") { exit(LinkedUpgradesTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--download-test") { exit(DownloadAheadTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--progress-test") { exit(DownloadProgressTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--tools-test") { exit(AppleToolsTest.run() ? 0 : 1) }
        if CommandLine.arguments.contains("--trends-test") { exit(trendsTest() ? 0 : 1) }
        if CommandLine.arguments.contains("--password-test") { passwordTest() }
        guard let runner = BrewRunner() else { print("brew introuvable"); exit(1) }
        if CommandLine.arguments.contains("--askpass-test") { askpassTest(); exit(0) }
        if CommandLine.arguments.contains("--applist-test") { exit(appListTest(runner) ? 0 : 1) }
        if CommandLine.arguments.contains("--services-test") { exit(servicesTest(runner) ? 0 : 1) }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            async let info = runner.run(["info", "--json=v2", "--installed"], timeout: 180)
            async let outdated = runner.run(["outdated", "--json=v2", "--greedy"], timeout: 180)
            async let services = runner.run(["services", "list", "--json"], timeout: 60)
            async let search = runner.run(["search", "--desc", "chromium"], timeout: 60)
            let (i, o, s, q) = await (info, outdated, services, search)
            do {
                var list = try BrewParser.packages(info: i.stdout, outdated: o.stdout, services: s.ok ? s.stdout : nil)
                let usage = ProcessScanner.usage(for: list, prefix: runner.prefix) ?? [:]
                for idx in list.indices { list[idx].apply(usage[list[idx].id]) }
                let outdatedList = list.filter(\.outdated)
                print("brew: \(runner.brewPath)")
                print("installés: \(list.filter { $0.kind == .formula }.count) formules, \(list.filter { $0.kind == .cask }.count) casks")
                print("en retard: \(outdatedList.filter { !$0.greedyOnly }.count) (+\(outdatedList.filter(\.greedyOnly).count) greedy)")
                print("utilisés:")
                for p in list where p.inUse { print("  \(p.id)  \(p.usageDescription)") }
                print("extensions actives (non bloquantes):")
                for p in list where p.extensionActive { print("  \(p.id)  \(p.runningExtensions.joined(separator: ", "))") }
                let auto = outdatedList.filter { !$0.pinned && !$0.inUse && !$0.needsAdmin }
                let running = list.filter { $0.kind == .formula && $0.inUse }
                print("auto-éligibles: \(auto.count)  protégés du nettoyage: \(Set(running.map(\.name) + running.flatMap(\.runtimeDeps)).sorted())")
                print("admin: " + list.filter(\.needsAdmin).map(\.name).joined(separator: ", "))
                print("exemples:")
                for p in outdatedList.prefix(5) { print("  \(p.id) \(p.installedVersion) -> \(p.latestVersion) greedyOnly=\(p.greedyOnly) apps=\(p.appPaths)") }
                let catalog = await HomebrewCatalog.current(online: true)
                print("catalogue: \(catalog.count) apps ; à confier:")
                for app in HandoverScanner.scan(catalog: catalog, packages: list) {
                    let casks = app.requests.map { "\($0.cask.token) \($0.cask.version) \($0.replacesApp ? "remplacée" : "rattachée")" }
                    print("  \(app.path) \(app.version ?? "?") -> \(casks.joined(separator: " | "))\(app.needsPassword ? " (mot de passe)" : "")")
                }
                let results = BrewParser.searchResults(q.stdoutString)
                print("recherche 'chromium': \(results.count) résultats, ex. \(results.prefix(3).map { "\($0.id) [\($0.displayName)] \($0.desc)" })")
                let counter = LineCounter()
                let dry = await runner.run(["upgrade", "--dry-run", "--formula", "btop"], timeout: 120) { line, _ in counter.add(line) }
                print("dry-run upgrade btop: status=\(dry.status) lignes reçues en direct=\(counter.lines.count) ex. \(counter.lines.prefix(3))")
            } catch {
                print("ERREUR d'analyse : \(error)")
            }
            done.signal()
        }
        done.wait()
        exit(0)
    }
}

final class LineCounter: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var lines: [String] = []
    func add(_ l: String) { lock.lock(); lines.append(l); lock.unlock() }
}

extension SelfTest {
    /// Ouvre les vraies fenêtres du mot de passe administrateur, sans lancer brew : saisie (ou Touch ID),
    /// puis une deuxième demande qui doit passer sans fenêtre, puis Touch ID si la case a été cochée.
    /// Le mot de passe n'est vérifié qu'avec `sudo -k /usr/bin/true` et n'est jamais affiché.
    static func passwordTest() {
        var finished = false
        Task { @MainActor in
            func describe(_ choice: AdminPasswordPrompt.Choice) -> String {
                switch choice {
                case .password: return "mot de passe obtenu"
                case .skip: return "continuer sans ces apps"
                case .cancel: return "annulé"
                }
            }
            setvbuf(stdout, nil, _IOLBF, 0)
            print("Touch ID disponible=\(TouchIDPassword.isAvailable) activé=\(TouchIDPassword.isEnabled)")
            let first = await AdminPasswordPrompt.ask(operations: ["Essai 1 (rien n'est installé)"], allowSkip: true)
            print("1re demande : \(describe(first))")
            guard case .password = first else { finished = true; return }
            let start = Date()
            let second = await AdminPasswordPrompt.ask(operations: ["Essai 2 (rien n'est installé)"], allowSkip: false)
            print("2e demande : \(describe(second)) en \(Int(Date().timeIntervalSince(start) * 1000)) ms (attendu : sans fenêtre)")
            AdminPasswordCache.shared.clear()
            print("Touch ID activé=\(TouchIDPassword.isEnabled) ; mémoire vidée, 3e demande (Touch ID si activé)")
            print("3e demande : \(describe(await AdminPasswordPrompt.ask(operations: ["Essai 3 (rien n'est installé)"], allowSkip: false)))")
            finished = true
        }
        while !finished {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
            // La fenêtre principale s'ouvre d'elle-même : elle n'a rien à faire dans cet essai.
            MainActor.assumeIsolated {
                for window in NSApp.windows where !(window is NSPanel) && window.isVisible { window.orderOut(nil) }
            }
        }
        exit(0)
    }
}

extension SelfTest {
    /// Vérifie le tube du mot de passe et la fenêtre de secours sans lancer sudo ni afficher de fenêtre.
    static func askpassTest() {
        func runScript(_ path: String) -> (Int32, String) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
            return (p.terminationStatus, String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        }
        let session = AskpassSession.provided("s3cr3t 'quote\"")
        for i in 1...3 {
            let (status, output) = runScript(session.path)
            print("lecture \(i): status=\(status) ok=\(output == "s3cr3t 'quote\"\n")")
        }
        let start = Date()
        let dir = URL(fileURLWithPath: session.path).deletingLastPathComponent()
        session.finish()
        print("fermeture en \(Int(Date().timeIntervalSince(start) * 1000)) ms, dossier effacé=\(!FileManager.default.fileExists(atPath: dir.path))")

        let dialog = AskpassSession.dialog(operation: "Test")
        let ddir = URL(fileURLWithPath: dialog.path).deletingLastPathComponent()
        FileManager.default.createFile(atPath: ddir.appendingPathComponent("cancelled").path, contents: nil)
        let (status, output) = runScript(dialog.path)
        print("après annulation : status=\(status) sortie vide=\(output.isEmpty) (aucune fenêtre)")
        dialog.finish()
        print("dossier de secours effacé=\(!FileManager.default.fileExists(atPath: ddir.path))")
    }
}

extension SelfTest {
    /// Lit les services comme la section Services (brew, launchctl, netstat) et vérifie la lecture des ports.
    /// Les pièges des statistiques de Homebrew, sur des chiffres inventés, puis les vraies listes du jour.
    static func trendsTest() -> Bool {
        var ok = true
        func check(_ label: String, _ condition: Bool) {
            print("\(condition ? "ok" : "ÉCHEC") \(label)")
            if !condition { ok = false }
        }
        func analytics(_ key: String, _ total: Int, _ counts: [(String, Int)]) -> HomebrewTrendsSource.Analytics {
            let items = counts.map { "{\"\(key)\": \"\($0.0)\", \"count\": \"\($0.1.formatted(.number.locale(Locale(identifier: "en_US"))))\"}" }
            let json = "{\"total_count\": \(total), \"items\": [\(items.joined(separator: ","))]}"
            return try! JSONDecoder().decode(HomebrewTrendsSource.Analytics.self, from: Data(json.utf8))
        }
        // Apps : 1 000 000 installations sur 30 jours, 3 000 000 sur 90 (2 000 000 sur les 60 jours d'avant).
        let casks30 = analytics("cask", 1_000_000, [("big", 100_000), ("steady", 20_000), ("riser", 10_000),
                                                    ("some/tap/linux-app", 50_000), ("microsoft-auto-update", 40_000),
                                                    ("big@latest", 30_000), ("newcomer", 600), ("tiny", 100)])
        let casks90 = analytics("cask", 3_000_000, [("big", 300_000), ("steady", 60_000), ("riser", 12_000),
                                                    ("some/tap/linux-app", 50_000), ("microsoft-auto-update", 40_000),
                                                    ("big@latest", 30_000), ("newcomer", 600), ("tiny", 300)])
        let requested30 = analytics("formula", 2_000_000, [("tool", 40_000), ("libthing", 30_000), ("python@3.14", 20_000), ("python@3.13", 10_000)])
        let requested90 = analytics("formula", 6_000_000, [("tool", 120_000), ("libthing", 90_000), ("python@3.14", 30_000), ("python@3.13", 30_000)])
        let installs30 = analytics("formula", 5_000_000, [("tool", 41_000), ("libthing", 300_000), ("python@3.14", 25_000), ("python@3.13", 12_000)])
        let t = HomebrewTrendsSource.compute(casks: (casks30, casks90), formulae: (requested30, requested90), formulaeInstalls: installs30)
        let popular = t.popular.map(\.id), rising = t.rising.map(\.id)
        print("populaires : \(popular)\nen hausse : \(rising)")
        check("rangées par nombre d'installations : big, tool, steady", Array(popular.prefix(3)) == ["cask:big", "formula:tool", "cask:steady"])
        check("tap tiers écarté", !popular.contains("cask:some/tap/linux-app"))
        check("composant d'une autre app écarté", !popular.contains("cask:microsoft-auto-update"))
        check("big@latest écarté, big existe", !popular.contains("cask:big@latest"))
        check("bibliothèque installée surtout comme dépendance écartée", !popular.contains("formula:libthing"))
        check("une seule édition de python, la plus installée", popular.contains("formula:python@3.14") && !popular.contains("formula:python@3.13"))
        check("trop peu installé : écarté", !popular.contains("cask:tiny"))
        check("riser en hausse (1 % contre 0,1 %)", rising.first == "cask:riser")
        check("même part qu'avant : pas en hausse", !rising.contains("cask:big") && !rising.contains("cask:steady"))
        check("tout nouveau mais peu installé : pas de hausse infinie", !rising.contains("cask:newcomer"))
        check("python@3.13 n'est pas monté en hausse à la place de 3.14", !rising.contains("formula:python@3.13"))

        guard CommandLine.arguments.contains("--live") else { return ok }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            if let live = await HomebrewTrendsSource.current(online: true) {
                print("\nAujourd'hui, les plus installées : " + live.popular.prefix(15).map(\.id).joined(separator: ", "))
                print("En hausse : " + live.rising.prefix(15).map(\.id).joined(separator: ", "))
            } else { print("statistiques introuvables") }
            done.signal()
        }
        done.wait()
        return ok
    }

    static func servicesTest(_ runner: BrewRunner) -> Bool {
        var ok = true
        func check(_ label: String, _ condition: Bool) {
            print("\(condition ? "ok" : "ÉCHEC") \(label)")
            if !condition { ok = false }
        }
        let sample = """
        tcp4       0      0  127.0.0.1.8384         *.*                    LISTEN                 0            0  131072  131072        syncthing:21585  00100 00000006 00000000002654e7 00000000 00000800      1      0 000000
        tcp46      0      0  *.22000                *.*                    LISTEN                 0            0  131072  131072        syncthing:21585  00100 00000206 00000000002654de 00000000 00000800      1      0 000000
        tcp6       0      0  ::1.7679               *.*                    LISTEN                 0            0  131072  131072     Google Drive:68930  00100 00000006 00000000004d0e54 00000001 00000800      1      0 000000
        tcp4       0      0  192.168.1.10.50000     1.2.3.4.443            ESTABLISHED            0            0  131072  131072        syncthing:21585  00100 00000006 00000000002654e7 00000000 00000800      1      0 000000
        """
        let parsed = ServiceScanner.parseNetstat(sample)
        check("netstat : deux ports pour syncthing", parsed[21585] == [ListeningPort(number: 8384, localOnly: true), ListeningPort(number: 22000, localOnly: false)])
        check("netstat : nom de processus avec une espace", parsed[68930] == [ListeningPort(number: 7679, localOnly: true)])
        check("netstat : connexion établie ignorée", parsed.count == 2)
        let nettop = ServiceScanner.parseNettop("""
        ,state,
        syncthing.21585,,
        tcp6 *.22000<->*.*,Listen,
        tcp4 127.0.0.1:8384<->*:*,Listen,
        tcp4 192.168.1.10:50000<->1.2.3.4:443,Established,
        Google Drive.68930,,
        tcp6 ::1.7679<->*.*,Listen,
        ssh.4081,,
        tcp4 192.168.1.10:50001<->1.2.3.4:22,Established,
        """)
        check("nettop : mêmes ports que netstat", nettop == parsed)
        check("ports : la lecture retrouve un port ouvert à l'instant", ServiceScanner.findsOwnPort())
        check("ports : une lecture toujours vide est repérée", !ServiceScanner.findsOwnPort { [:] })
        check("ports : une lecture qui ne voit que les autres est repérée", !ServiceScanner.findsOwnPort { parsed })
        let running = ProcessScanner.executablePaths()
        check("programmes : Brasseur et le système sont visibles", ProcessScanner.isReliable(running))
        check("programmes : une liste vide est repérée", !ProcessScanner.isReliable([]))
        check("programmes : ne voir que soi est repéré", !ProcessScanner.isReliable(running.filter { !$0.hasPrefix("/System/") }))
        check("accès au disque : fichier disparu, impossible à vérifier", PermissionStore.hasFullDiskAccess(path: "/Library/fichier-absent-\(UUID())") == nil)
        check("accès au disque : fichier ouvert, autorisé", PermissionStore.hasFullDiskAccess(path: "/etc/hosts") == true)
        check("accès au disque : le fichier testé existe encore", PermissionStore.hasFullDiskAccess() != nil)

        let done = DispatchSemaphore(value: 0)
        Task.detached {
            let start = Date()
            let r = await runner.run(["services", "info", "--all", "--json"], timeout: 60)
            let read = Date().timeIntervalSince(start)
            let scanStart = Date()
            let list = ServiceScanner.scan(json: r.ok ? r.stdout : Data("[]".utf8))
            print("brew services info : \(Int(read * 1000)) ms, launchctl + ports : \(Int(Date().timeIntervalSince(scanStart) * 1000)) ms")
            check("lecture des services", list != nil)
            for s in list ?? [] {
                let launch = s.registered ? (s.system ? "démarrage du Mac" : "ouverture de session") : "non inscrit"
                print("  \(s.name) [\(s.label)] \(s.stateLabel) chargé=\(s.loaded) pid=\(s.pid.map(String.init) ?? "-") ports=\(s.portsText.isEmpty ? "-" : s.portsText) \(launch)\(s.system ? " système" : "") journal=\(s.logFiles.first ?? "-")")
                print("    actions : démarrer=\(ServiceAction.start.steps(for: s)) arrêter=\(ServiceAction.stop.steps(for: s)) lancement=\(s.launchControl)")
            }
            done.signal()
        }
        done.wait()
        return ok
    }
}
