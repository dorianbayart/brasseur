import AppKit
import SwiftUI

struct BrasseurApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        // L'icône de la barre des menus (AppKit) ouvre la fenêtre avec l'action SwiftUI :
        // sans Dock ni fenêtre, il n'y a pas d'autre moyen fiable de la recréer.
        let _ = WindowOpener.action = openWindow
        Window("Brasseur", id: "main") {
            MainView()
                .environmentObject(model)
                .windowMinimumSize(width: 920, height: minimumHeight)
        }
        .defaultSize(width: 1280, height: 820)
        .defaultLaunchBehavior(UserDefaults.standard.object(forKey: "openWindowAtLaunch") as? Bool == false || AppDelegate.launchedByCommand
                               ? .suppressed : .presented)
        .commands {
            // À propos : le même panneau que depuis le menu de la barre des menus (sous-titre traduit).
            CommandGroup(replacing: .appInfo) {
                Button(tr("À propos de Brasseur")) { AppDelegate.showAbout() }
            }
            CommandGroup(replacing: .appSettings) {
                Button(tr("Réglages…")) { AppDelegate.showSettings() }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .importExport) { AppListCommands() }
            WindowCommands()
            HelpCommands()
            CommandMenu("Brew") {
                Button(tr("Rechercher les mises à jour")) { model.checkForUpdates() }
                    .keyboardShortcut("r")
                    // Grisé hors ligne, comme dans la barre d'outils et le menu de la barre des menus.
                    .disabled(!model.isOnline)
                Button(tr("Mettre à jour les paquets non utilisés")) { model.upgrade(.allExceptInUse) }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                    // Une entrée du menu Brew reste à sa place : grisée quand aucun paquet non utilisé n'attend.
                    .disabled(!model.pendingPackages.contains { !$0.inUse })
                Button(tr("Tout mettre à jour")) { UpgradeConfirmation.upgradeAskingIfNeeded(.all) }
                    .disabled(model.pendingCount == 0)
                Divider()
                Button(tr("Supprimer les anciennes versions (brew cleanup)")) { model.cleanup() }
                Button(tr("Supprimer les dépendances inutiles (brew autoremove)")) { model.autoremove() }
                Button(tr("Diagnostiquer Homebrew (brew doctor)")) { model.doctor() }
                Divider()
                Button(tr("Arrêter les opérations")) { model.cancelAll() }
                    .keyboardShortcut(".")
                    .disabled(!model.isBusy)
            }
        }
    }
}

#if TOURNAGE
/// Fenêtre plus basse pour les captures (scripts/tournage.sh).
private let minimumHeight: CGFloat = 400
#else
private let minimumHeight: CGFloat = 560
#endif

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Icône de la barre des menus et son menu.
    @MainActor private var statusItem: StatusItemController?
    /// Pastille de l'icône du Dock.
    @MainActor private var dockTile: DockTileController?
    private var sigterm: DispatchSourceSignal?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--selftest") { SelfTest.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Sans fenêtre, macOS peut fermer de lui-même une app jugée inactive (« automatic termination ») :
        // Brasseur doit rester dans la barre des menus.
        ProcessInfo.processInfo.disableAutomaticTermination(tr("Brasseur reste dans la barre des menus"))
        MainActor.assumeIsolated {
            AppModel.shared.start()
            statusItem = StatusItemController()
            dockTile = DockTileController()
        }
        ControlServer.shared.start()
        // `kill` / `pkill` : quitter proprement, pour arrêter aussi les lectures brew en cours.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        sigterm = source
        MainActor.assumeIsolated {
            // macOS restaure l'état précédent (parfois sans fenêtre) : on respecte le réglage.
            if AppModel.shared.openWindowAtLaunch && !Self.launchedByCommand {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Self.showMainWindow() }
            }
        }
    }

    /// Clic sur l'icône du Dock sans fenêtre visible : on rouvre la fenêtre principale.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MainActor.assumeIsolated { Self.showMainWindow() } }
        return true
    }

    @MainActor static func showMainWindow() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.title == "Brasseur" && $0.canBecomeMain }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        if let open = WindowOpener.action {
            open(id: "main")
            return
        }
        // Fenêtre fermée : SwiftUI la propose dans le menu Fenêtre, on déclenche cette entrée.
        if let menu = NSApp.windowsMenu, let index = menu.items.firstIndex(where: { $0.title == "Brasseur" }) {
            menu.performActionForItem(at: index)
        }
    }

    /// Lancé par la commande `brasseur` : sans ouvrir la fenêtre, quel que soit le réglage.
    static let launchedByCommand = CommandLine.arguments.contains(ControlClient.launchArgument)

    /// Version affichée à l'utilisateur (posée par la CI depuis le tag de la release).
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// Panneau « À propos » standard de macOS : icône, nom, version, liens vers le site, GitHub et les dons.
    /// Le sous-titre remplace celui d'Info.plist, qui n'est pas traduit ; `.version` vide masque le numéro de build.
    @MainActor static func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .version: "",
            .credits: aboutLinks,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): tr("Homebrew en pilote automatique"),
        ])
        AboutLinkHandler.attach()
    }

    /// Page des nouveautés sur le site : l'adresse du lien « Voir les nouveautés » du panneau À propos.
    /// AboutLinkHandler l'ouvre dans la fenêtre ; s'il n'a pas pu s'accrocher au panneau, le site prend le relais.
    static let whatsNewURL = HelpCommands.siteURL(en: "/whats-new/", fr: "/fr/nouveautes/")

    /// « Site · GitHub · Soutenir Brasseur », centré ; le site et le README s'ouvrent dans la langue de l'app.
    /// Le README liste les trois pages de don (GitHub Sponsors, Ko-fi, Liberapay).
    private static var aboutLinks: NSAttributedString {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: center,
        ]
        func link(_ title: String, _ url: URL?) -> NSAttributedString {
            var attributes = base
            attributes[.link] = url
            return NSAttributedString(string: title, attributes: attributes)
        }
        let text = NSMutableAttributedString(attributedString: link(tr("Voir les nouveautés"), whatsNewURL))
        text.append(NSAttributedString(string: "\n", attributes: base))
        text.append(link(tr("Site"), HelpCommands.siteURL(en: "/", fr: "/fr/")))
        let separator = NSAttributedString(string: "  ·  ", attributes: base)
        text.append(separator)
        text.append(link("GitHub", URL(string: HelpCommands.repository)))
        text.append(separator)
        text.append(link(tr("Soutenir Brasseur"), URL(string: HelpCommands.repository
            + (L10n.isFrench ? "/blob/main/README.fr.md#soutenir-brasseur" : "/blob/main/README.md#support-brasseur"))))
        return text
    }

    /// Les nouveautés sont une section de la fenêtre principale.
    @MainActor static func showWhatsNew() {
        WindowState.shared.section = .whatsNew
        showMainWindow()
    }

    /// Les réglages sont une section de la fenêtre principale.
    @MainActor static func showSettings() {
        WindowState.shared.section = .settings
        showMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        ControlServer.shared.stop()
        MainActor.assumeIsolated { AppModel.shared.runner?.terminateReads() }
    }

    /// Fermer la fenêtre ne quitte pas : Brasseur reste dans la barre des menus.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Menus Édition et Présentation : recherche (⌘F), sections (⌘1 à ⌘4) et inspecteur (⌃⌘I).
struct WindowCommands: Commands {
    @ObservedObject private var ui = WindowState.shared

    var body: some Commands {
        // Édition : ⌘F met le focus dans le champ de recherche de la section (remplace le sous-menu
        // Rechercher du texte, qui ne servait à rien dans ces champs d'une ligne).
        CommandGroup(replacing: .textEditing) {
            Button(tr("Rechercher…")) { WindowState.shared.focusSearch() }
                .keyboardShortcut("f")
                .disabled(!ui.section.isSearchable)
        }
        // Présentation : les sections de la barre latérale (⌘1 à ⌘4) et l'inspecteur (⌃⌘I).
        CommandGroup(before: .sidebar) {
            ForEach(SidebarItem.visible, id: \.self) { item in
                Button(item.title) {
                    WindowState.shared.section = item
                    AppDelegate.showMainWindow()
                }
                .keyboardShortcut(item.shortcut)
            }
            Divider()
            Button(ui.inspectorVisible ? tr("Masquer l'inspecteur") : tr("Afficher l'inspecteur")) {
                WindowState.shared.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
            .disabled(!ui.section.hasInspector)
            Divider()
        }
    }
}

/// Menu Aide : le site de Brasseur et ses guides, dans la langue de l'app, et les problèmes sur GitHub.
/// Sans lui, macOS affiche « L'aide de Brasseur n'est pas disponible ».
struct HelpCommands: Commands {
    /// Adresses du site (voir site/build.py et l'en-tête des guides dans site/guides/<langue>/).
    private static let site = "https://brasseur.0xdba.dev"
    static let repository = "https://github.com/dorianbayart/brasseur"
    private static let issues = repository + "/issues"

    private struct Guide {
        let title: String
        let en: String
        let fr: String
    }

    private static var guides: [Guide] {
        [
            Guide(title: tr("Mettre à jour Homebrew automatiquement"),
                  en: "/guides/update-homebrew-automatically/", fr: "/fr/guides/mettre-a-jour-homebrew-automatiquement/"),
            Guide(title: tr("brew update ou brew upgrade"),
                  en: "/guides/brew-update-vs-brew-upgrade/", fr: "/fr/guides/brew-update-ou-brew-upgrade/"),
            Guide(title: "brew upgrade --greedy",
                  en: "/guides/brew-upgrade-greedy/", fr: "/fr/guides/brew-upgrade-greedy/"),
            Guide(title: tr("Redémarrer les services brew"),
                  en: "/guides/restart-brew-services-after-upgrade/", fr: "/fr/guides/redemarrer-les-services-brew/"),
        ]
    }

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(tr("Aide de Brasseur")) { Self.open(en: "/", fr: "/fr/") }
                .keyboardShortcut("?")
            Button(tr("Questions fréquentes")) { Self.open(en: "/#faq", fr: "/fr/#faq") }
            Divider()
            // Les guides du site, sous leur titre court (le même que dans le menu du site).
            ForEach(Self.guides, id: \.en) { guide in
                Button(guide.title) { Self.open(en: guide.en, fr: guide.fr) }
            }
            Button(tr("Tous les guides")) { Self.open(en: "/guides/", fr: "/fr/guides/") }
            Divider()
            Button(tr("Signaler un problème")) {
                if let url = URL(string: Self.issues) { NSWorkspace.shared.open(url) }
            }
        }
    }

    /// Page du site dans la langue de l'app.
    static func siteURL(en: String, fr: String) -> URL? {
        URL(string: site + (L10n.isFrench ? fr : en))
    }

    private static func open(en: String, fr: String) {
        guard let url = siteURL(en: en, fr: fr) else { return }
        NSWorkspace.shared.open(url)
    }
}

extension View {
    /// Taille minimale de la fenêtre : au moins width × height, davantage si le contenu en demande plus.
    /// `.frame(minWidth:)` mesurait le contenu à cette largeur, où la barre latérale accepte toujours de tenir :
    /// la fenêtre restait à 920 points et, l'inspecteur ouvert, le contenu débordait des deux côtés
    /// (barre latérale et barre d'état coupées). Mesuré à largeur nulle, le contenu donne son vrai minimum
    /// et la fenêtre s'élargit à l'ouverture de l'inspecteur, comme une vue partagée d'AppKit.
    func windowMinimumSize(width: CGFloat, height: CGFloat) -> some View {
        WindowMinimumSize(width: width, height: height) { self }
    }
}

private struct WindowMinimumSize: Layout {
    let width: CGFloat
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return CGSize(width: width, height: height) }
        let size = content.sizeThatFits(proposal)
        return CGSize(width: max(size.width, width), height: max(size.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Action SwiftUI d'ouverture de fenêtre, lue dans le corps de l'app pour servir au code AppKit.
@MainActor
enum WindowOpener {
    static var action: OpenWindowAction?
}


/// Le panneau À propos est celui de macOS : ses liens s'ouvrent dans le navigateur. Celui des nouveautés
/// ouvre plutôt la section de la fenêtre : on se pose comme délégué du texte des crédits pour l'intercepter.
@MainActor
private final class AboutLinkHandler: NSObject, NSTextViewDelegate {
    static let shared = AboutLinkHandler()

    static func attach() {
        guard let url = AppDelegate.whatsNewURL else { return }
        for window in NSApp.windows where window.isVisible {
            if let textView = textView(in: window.contentView, linking: url) {
                textView.delegate = shared
                return
            }
        }
    }

    /// Le texte des crédits : celui qui contient le lien des nouveautés.
    private static func textView(in view: NSView?, linking url: URL) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView, let storage = textView.textStorage {
            var found = false
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, _, stop in
                if (value as? URL) == url { found = true; stop.pointee = true }
            }
            if found { return textView }
        }
        for sub in view.subviews {
            if let textView = textView(in: sub, linking: url) { return textView }
        }
        return nil
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard (link as? URL) == AppDelegate.whatsNewURL else { return false }
        textView.window?.close()
        AppDelegate.showWhatsNew()
        return true
    }
}
