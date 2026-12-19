#if TOURNAGE
import AppKit
import SwiftUI

/// Tournage des captures et des vidéos du README et du site : voir scripts/tournage.sh.
/// Compilé seulement avec -DTOURNAGE, jamais dans une version publiée.
///
/// Les paquets installés et les services sont ceux du Mac. Les mises à jour disponibles sont fixées par le jeu
/// choisi (variable JEU), et toute commande brew qui changerait quelque chose est simulée : rien ne bouge sur le Mac.
/// Le script pilote l'app par un fichier d'ordres (variable ORDRES), lu même pendant qu'un menu est ouvert,
/// et par le pointeur et le clavier.
@MainActor
final class Tournage {
    static let shared = Tournage()
    /// Pour la section Rechercher : choisir le premier résultat.
    static let choisirResultat = Notification.Name("tournage.choisirResultat")

    private let env = ProcessInfo.processInfo.environment

    /// Une mise à jour disponible, telle que la montrent les captures.
    private struct Faux {
        let kind: PackageKind
        let name: String
        let title: String
        let from: String
        let to: String
        var inUse = false
        var admin = false
        var id: String { BrewPackage.makeID(kind, name) }
    }

    private let faux: [Faux]
    /// Paquets mis à jour pendant le tournage.
    private var faits = Set<String>()
    /// Paquets installés pendant le tournage (Rechercher).
    private var installes: [BrewPackage] = []
    /// Services simulés, par nom : vrai s'il tourne.
    private var services: [String: Bool] = [:]
    /// Paquet sur lequel la mise à jour s'arrête, le temps d'une capture (variable PAUSE).
    private var pause: String?
    private var reprise: CheckedContinuation<Void, Never>?
    /// Durée des étapes simulées, en secondes.
    private let pas: Double
    private var barre: NSStatusItem?
    private var decor: NSWindow?
    private var lecteur: Timer?
    /// Action du bouton de la carte du menu (StatusItemController).
    var carte: (() -> Void)?

    private init() {
        pause = env["PAUSE"]
        pas = Double(env["PAS"] ?? "") ?? 0.8
        switch env["JEU"] ?? "fenetre" {
        case "menu":
            faux = [
                Faux(kind: .cask, name: "docker-desktop", title: "Docker Desktop", from: "4.101.0", to: "4.102.0", inUse: true, admin: true),
                Faux(kind: .formula, name: "ffmpeg", title: "ffmpeg", from: "9.0.2", to: "9.1"),
                Faux(kind: .cask, name: "firefox", title: "Mozilla Firefox", from: "161.0.1", to: "162.0", inUse: true),
                Faux(kind: .cask, name: "vlc", title: "VLC", from: "3.0.23", to: "3.0.24"),
                Faux(kind: .formula, name: "wget", title: "wget", from: "1.24.5", to: "1.25.0"),
            ]
        case "maj":
            faux = [
                Faux(kind: .cask, name: "claude-code@latest", title: "Claude Code", from: "2.1.345", to: "2.1.346"),
                Faux(kind: .formula, name: "ffmpeg", title: "ffmpeg", from: "9.0.2", to: "9.1"),
                Faux(kind: .cask, name: "firefox", title: "Mozilla Firefox", from: "161.0.1", to: "162.0"),
                Faux(kind: .cask, name: "vlc", title: "VLC", from: "3.0.23", to: "3.0.24"),
                Faux(kind: .formula, name: "wget", title: "wget", from: "1.24.5", to: "1.25.0"),
            ]
        case "aucun":
            faux = []
        default:
            faux = [
                Faux(kind: .cask, name: "claude-code@latest", title: "Claude Code", from: "2.1.345", to: "2.1.346", inUse: true),
                Faux(kind: .cask, name: "docker-desktop", title: "Docker Desktop", from: "4.101.0", to: "4.102.0", inUse: true, admin: true),
                Faux(kind: .cask, name: "firefox", title: "Mozilla Firefox", from: "161.0.1", to: "162.0", inUse: true),
            ]
        }
        // SERVICES=syncthing:arrete,dbus:demarre
        for entry in (env["SERVICES"] ?? "").split(separator: ",") {
            let parts = entry.split(separator: ":").map(String.init)
            if parts.count == 2 { services[parts[0]] = parts[1] == "demarre" }
        }
    }

    // MARK: Données

    /// Retirée du tournage : ni dans les paquets installés, ni dans les apps à confier.
    private static let absente = "anydesk"

    func retouche(_ found: [HandoverApp]) -> [HandoverApp] {
        found.filter { !$0.casks.contains { $0.token == Self.absente } }
    }

    /// Fixe les mises à jour disponibles et l'utilisation des paquets, après chaque lecture de brew.
    func retouche(_ list: inout [BrewPackage]) {
        list.removeAll { $0.name == Self.absente }
        for i in list.indices {
            list[i].outdated = false
            list[i].greedyOnly = false
            list[i].latestVersion = list[i].installedVersion
            list[i].bundleVersion = nil
        }
        for f in faux {
            let done = faits.contains(f.id)
            var p: BrewPackage
            if let i = list.firstIndex(where: { $0.id == f.id }) {
                p = Self.copie(list[i], title: f.title, version: done ? f.to : f.from)
                list.remove(at: i)
            } else {
                p = Self.nouveau(f.kind, f.name, title: f.title, version: done ? f.to : f.from)
            }
            p.latestVersion = f.to
            p.outdated = !done
            p.needsAdmin = f.admin
            p.runningProcesses = f.inUse ? [f.title] : []
            list.append(p)
        }
        for p in installes where !list.contains(where: { $0.id == p.id }) { list.append(p) }
    }

    /// Les services simulés remplacent les vrais du même nom.
    func retouche(_ list: [BrewService]) -> [BrewService] {
        list.map { s in
            guard let running = services[s.name] else { return s }
            let ports = running ? [ListeningPort(number: 8384, localOnly: true), ListeningPort(number: 22000, localOnly: false)] : []
            return BrewService(name: s.name, label: s.label, state: running ? .running : .stopped, loaded: running,
                               pid: running ? 4242 : nil, exitCode: nil, registered: s.registered, system: false,
                               owner: running ? NSUserName() : nil, brewStatus: running ? "started" : "none",
                               file: s.file, command: s.command, logPath: s.logPath, errorLogPath: s.errorLogPath, ports: ports)
        }
    }

    private static func copie(_ p: BrewPackage, title: String, version: String) -> BrewPackage {
        BrewPackage(kind: p.kind, name: p.name, displayName: p.kind == .cask ? title : p.displayName, desc: p.desc,
                    homepage: p.homepage, installedVersion: version, latestVersion: version, outdated: false, greedyOnly: false,
                    pinned: p.pinned, onRequest: p.onRequest, autoUpdates: p.autoUpdates, needsAdmin: p.needsAdmin,
                    deprecated: p.deprecated, appPaths: p.appPaths, serviceStatus: p.serviceStatus, serviceUser: p.serviceUser,
                    runtimeDeps: p.runtimeDeps, caskDeps: p.caskDeps, size: p.size, tap: p.tap, sourcePath: p.sourcePath,
                    fullName: p.fullName)
    }

    private static func nouveau(_ kind: PackageKind, _ name: String, title: String, version: String,
                                desc: String = "", homepage: String? = nil) -> BrewPackage {
        BrewPackage(kind: kind, name: name, displayName: kind == .cask ? title : "", desc: desc, homepage: homepage,
                    installedVersion: version, latestVersion: version, outdated: false, greedyOnly: false, pinned: false,
                    onRequest: true, autoUpdates: false, needsAdmin: false, deprecated: false, appPaths: [])
    }

    // MARK: Commandes brew

    /// Commandes qui ne font que lire : elles passent. Les autres sont simulées.
    nonisolated private static let lectures: Set<String> = ["info", "outdated", "search", "desc", "list", "leaves", "deps", "uses",
                                                "config", "tap-info", "commands", "--prefix", "--repository", "--version"]

    nonisolated static func simule(_ args: [String], onLine: (@Sendable (String, Bool) -> Void)?) async -> CommandResult? {
        if let first = args.first, lectures.contains(first) { return nil }
        if args.first == "services", args.count > 1, ["list", "info"].contains(args[1]) { return nil }
        return await shared.simuler(args, onLine: onLine)
    }

    private func simuler(_ args: [String], onLine: (@Sendable (String, Bool) -> Void)?) async -> CommandResult {
        var out: [String] = []
        func line(_ text: String) { out.append(text); onLine?(text, false) }
        func wait(_ factor: Double = 1) async { try? await Task.sleep(for: .seconds(pas * factor)) }
        let names = args.dropFirst().filter { !$0.hasPrefix("-") }
        let kind: PackageKind = args.contains("--cask") ? .cask : .formula

        switch args.first {
        case "upgrade":
            let list = names.map { name in faux.first { $0.name == name && $0.kind == kind } }
            line("==> Fetching downloads for: " + names.joined(separator: ", "))
            for (name, f) in zip(names, list) {
                await wait(0.7)
                line("\u{2714}\u{FE0E} \(kind == .cask ? "Cask" : "Bottle") \(name) (\(f?.to ?? "1.0"))")
            }
            for name in names {
                await wait(0.4)
                line("==> Upgrading \(name)")
                if pause == name {
                    pause = nil
                    await withCheckedContinuation { reprise = $0 }
                }
                await wait(1.1)
                if let f = faux.first(where: { $0.name == name && $0.kind == kind }) { faits.insert(f.id) }
            }
        case "install":
            guard let name = names.first else { break }
            line("==> Fetching downloads for: \(name)")
            let info = await AppModel.shared.runner?.run(["info", "--json=v2", kind == .cask ? "--cask" : "--formula", name])
            let details = info.flatMap { Self.lireInfo($0.stdout, kind: kind) }
            await wait(1.2)
            line("\u{2714}\u{FE0E} \(kind == .cask ? "Cask" : "Bottle") \(name) (\(details?.version ?? "1.0"))")
            await wait(0.5)
            line("==> Installing \(kind == .cask ? "Cask " : "")\(name)")
            await wait(1.4)
            line("\u{1F37A}  \(name) was successfully installed!")
            installes.append(Self.nouveau(kind, name, title: details?.title ?? name, version: details?.version ?? "1.0",
                                          desc: details?.desc ?? "", homepage: details?.homepage))
        case "services":
            guard let verb = names.first, let name = names.dropFirst().first else { break }
            await wait(1.2)
            switch verb {
            case "start", "run", "restart": services[name] = true
            case "stop": services[name] = false
            default: break
            }
            line("==> Successfully \(verb == "stop" ? "stopped" : "started") `\(name)`")
        default:
            await wait(0.5)
        }
        return CommandResult(status: 0, stdout: Data(out.joined(separator: "\n").utf8), stderr: "", timedOut: false, cancelled: false)
    }

    private static func lireInfo(_ data: Data, kind: PackageKind)
        -> (title: String, version: String, desc: String, homepage: String?)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json[kind == .cask ? "casks" : "formulae"] as? [[String: Any]])?.first else { return nil }
        let title = (first["name"] as? [String])?.first ?? (first["name"] as? String) ?? ""
        let version = (first["version"] as? String) ?? ((first["versions"] as? [String: Any])?["stable"] as? String) ?? "1.0"
        return (title, version, first["desc"] as? String ?? "", first["homepage"] as? String)
    }

    // MARK: Pilotage

    /// Appelé à la fin de AppModel.start : prépare la scène, puis écrit « PRET » sur la sortie d'erreur.
    func lancer(_ model: AppModel) {
        // Un minuteur dans les modes communs tourne aussi pendant qu'un menu est ouvert, contrairement aux notifications.
        if let path = env["ORDRES"] {
            let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated { Tournage.shared.lireOrdres(path) }
            }
            RunLoop.main.add(timer, forMode: .common)
            lecteur = timer
        }
        Task {
            while !model.loaded { try? await Task.sleep(for: .milliseconds(200)) }
            let vue = env["VUE"] ?? "updates"
            let window = NSApp.windows.first { $0.title == "Brasseur" && $0.canBecomeMain }
            if vue == "aucune" {
                window?.orderOut(nil)
            } else {
                WindowState.shared.section = SidebarItem(rawValue: vue) ?? .updates
                let width = Double(env["LARGEUR"] ?? "") ?? 920
                let height = Double(env["HAUTEUR"] ?? "") ?? 612
                window?.setFrame(NSRect(x: 250, y: 250, width: width, height: height), display: true)
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .seconds(2))
                // Barre latérale grise, comme une fenêtre que l'on regarde ; Rechercher garde son champ actif.
                if vue != "search" { window?.makeFirstResponder(nil) }
            }
            // Le temps des icônes et des tailles.
            try? await Task.sleep(for: .seconds(Double(env["ATTENTE"] ?? "") ?? 4))
            if let frame = barre?.button?.window?.frame, let screen = NSScreen.screens.first {
                ecrire("BARRE \(Int(frame.minX)) \(Int(screen.frame.maxY - frame.maxY)) \(Int(frame.width)) \(Int(frame.height))")
            }
            if let window { ecrire("FENETRE \(window.windowNumber)") }
            ecrire("PRET")
        }
    }

    func attacher(_ item: NSStatusItem) { barre = item }

    private func ecrire(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }

    private func lireOrdres(_ path: String) {
        let taken = path + ".lu"
        guard rename(path, taken) == 0, let text = try? String(contentsOfFile: taken, encoding: .utf8) else { return }
        unlink(taken)
        for order in text.split(separator: "\n") { ordre(String(order)) }
    }

    private func ordre(_ order: String) {
        let parts = order.split(separator: ":", maxSplits: 1).map(String.init)
        ecrire("ORDRE \(order)")
        switch parts.first {
        case "menu":
            // Depuis un minuteur et non depuis la file principale : le menu ouvert, elle doit continuer à
            // tourner (c'est elle qui fait avancer les tâches de Brasseur).
            let timer = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated { Tournage.shared.barre?.button?.performClick(nil) }
            }
            RunLoop.main.add(timer, forMode: .common)
        case "maj":
            AppModel.shared.upgrade(.allExceptInUse)
        case "carte":
            carte?()
        case "activer":
            MenuActionView.recentlyHighlighted?.activate()
        case "reprendre":
            reprise?.resume()
            reprise = nil
        case "choisir":
            NotificationCenter.default.post(name: Self.choisirResultat, object: nil)
        case "cadre":
            // La fiche d'un résultat élargit la fenêtre : la remettre à la taille de la scène.
            let env = ProcessInfo.processInfo.environment
            if let window = NSApp.windows.first(where: { $0.title == "Brasseur" && $0.canBecomeMain }) {
                let width = Double(env["LARGEUR"] ?? "") ?? 920
                window.setFrame(NSRect(origin: window.frame.origin, size: CGSize(width: width, height: window.frame.height)),
                                display: true)
            }
        case "installer":
            if parts.count == 2 { AppModel.shared.install(.cask, parts[1]) }
        case "decor":
            montrerDecor(menu: parts.count == 2 && parts[1] == "menu")
        default:
            ecrire("ORDRE INCONNU \(order)")
        }
    }

    /// Fond de la vidéo : le dégradé ambré du hero, autour de l'icône de la barre des menus ou de la fenêtre.
    /// Pour un menu, il passe aussi devant la vraie barre des menus (et son voyant d'enregistrement) :
    /// une bande sombre la remplace, sous l'icône de Brasseur. Le flou des menus et de la barre latérale le reprend.
    private func montrerDecor(menu: Bool) {
        guard let screen = NSScreen.screens.first else { return }
        let main = NSApp.windows.first { $0.title == "Brasseur" && $0.canBecomeMain }
        let barHeight = screen.frame.maxY - screen.visibleFrame.maxY
        // Zone du dégradé, en points depuis le haut à gauche de l'écran.
        var zone: CGRect
        if menu, let bar = barre?.button?.window?.frame {
            // Le menu s'ouvre sous l'icône, vers la droite (ou vers la gauche au bord de l'écran).
            zone = CGRect(x: bar.minX - 300, y: 0, width: 760, height: 640)
        } else if let frame = main?.frame {
            // À droite, la place de l'inspecteur, qui élargit la fenêtre quand on choisit un résultat.
            zone = CGRect(x: frame.minX - 120, y: screen.frame.maxY - frame.maxY - 120, width: frame.width + 560, height: frame.height + 240)
        } else {
            zone = CGRect(origin: .zero, size: screen.frame.size)
        }
        let w = decor ?? NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.title = "Décor"
        w.isReleasedWhenClosed = false
        w.ignoresMouseEvents = true
        w.hasShadow = false
        w.contentView = NSHostingView(rootView: Decor(zone: zone, barHeight: menu ? barHeight : 0))
        w.setFrame(screen.frame, display: true)
        if menu {
            w.level = .mainMenu
            w.orderFrontRegardless()
        } else if let main {
            w.level = .normal
            w.order(.below, relativeTo: main.windowNumber)
        }
        decor = w
        ecrire("DECOR \(w.windowNumber)")
    }
}

private struct Decor: View {
    let zone: CGRect
    let barHeight: CGFloat
    static let light = Color(red: 0xfe / 255, green: 0xd2 / 255, blue: 0x67 / 255)
    static let dark = Color(red: 0xe2 / 255, green: 0x7a / 255, blue: 0x23 / 255)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.dark
            LinearGradient(colors: [Self.light, Self.dark], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: zone.width, height: zone.height)
                .offset(x: zone.minX, y: zone.minY)
            if barHeight > 0 {
                Color.black.opacity(0.42).frame(height: barHeight)
            }
        }
        .ignoresSafeArea()
    }
}
#endif
