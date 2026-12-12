import AppKit
import Combine

/// Icône de la barre des menus : le menu s'ouvre à l'appui, sans délai, comme les autres icônes de macOS.
/// Le menu reste attaché à l'icône et se reconstruit juste avant chaque ouverture (menuNeedsUpdate).
/// La fenêtre s'ouvre par l'entrée « Ouvrir Brasseur » du menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var observation: AnyCancellable?
    private var refreshScheduled = false
    private var model: AppModel { AppModel.shared }

    override init() {
        super.init()
        item.button?.imagePosition = .imageLeading
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        // objectWillChange précède la modification : la mise à jour se fait au tour suivant de la boucle,
        // une seule fois pour toutes les modifications d'un même tour (une file qui avance en publie plusieurs).
        observation = model.objectWillChange.sink { [weak self] _ in
            guard let self, !self.refreshScheduled else { return }
            self.refreshScheduled = true
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.refreshScheduled = false
                    self.refreshButton()
                }
            }
        }
        refreshButton()
    }

    private func refreshButton() {
        guard let button = item.button else { return }
        let count = model.pendingCount
        let busy = model.currentTask != nil
        let symbol: String
        if busy { symbol = "arrow.triangle.2.circlepath" }
        else if !model.isOnline && count == 0 { symbol = "wifi.slash" }
        else { symbol = count > 0 ? "mug.fill" : "mug" }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Brasseur")
        image?.isTemplate = true
        if button.image?.name() != symbol {
            image?.setName(symbol)
            button.image = image
        }
        let title = count > 0 ? "\(count)" : ""
        if button.title != title {
            button.attributedTitle = NSAttributedString(string: title, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                .baselineOffset: 0,
            ])
        }
        let summary = self.summary
        button.toolTip = summary
        // VoiceOver lit l'état, pas seulement le nom du symbole : « Brasseur, 4 mises à jour disponibles ».
        var spoken = ["Brasseur", summary]
        if let task = model.currentTask { spoken.append(tr("En cours : %@", task)) }
        if !model.isOnline { spoken.append(tr("Hors ligne")) }
        let label = spoken.joined(separator: ", ")
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
    }

    /// Mêmes mots que la fenêtre : des mises à jour « disponibles » (« en attente » veut dire « dans la file »).
    /// Avant la lecture des paquets (ou si elle échoue, Homebrew absent par exemple), « Tout est à jour » serait faux.
    private var summary: String {
        if !model.loaded {
            return model.loadError == nil ? tr("Lecture des paquets…") : tr("Impossible de lire les paquets")
        }
        let count = model.pendingCount
        return count > 0 ? trn(count, "%d mise à jour disponible", "%d mises à jour disponibles") : tr("Tout est à jour")
    }

    // MARK: Menu

    /// Appelé juste avant l'ouverture du menu : son contenu suit l'état du moment.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let pending = model.pendingPackages

        menu.addItem(info(summary))
        if let task = model.currentTask { menu.addItem(info(tr("En cours : %@", task))) }
        if !model.isOnline {
            menu.addItem(info(tr("Hors ligne : vérifications en pause")))
        } else if let error = model.lastCheckError {
            menu.addItem(info(tr("La vérification a échoué : %@", error)))
        } else if let date = model.lastCheck {
            menu.addItem(info(tr("Dernière vérification : %@", relativeDate(date))))
        }

        if !pending.isEmpty {
            menu.addItem(.separator())
            for p in pending.prefix(15) {
                let id = p.id
                // Un paquet utilisé (app ouverte, service, programme en cours) n'est jamais mis à jour
                // sur un simple clic : une alerte dit ce qui sera fermé ou redémarré.
                // Le nom affiché dans la fenêtre (« Docker Desktop », pas « docker-desktop ») et des versions courtes.
                menu.addItem(action("\(p.title)  \(p.versionChange)" + suffix(p)) {
                    UpgradeConfirmation.upgradeAskingIfNeeded(.ids([id]))
                })
            }
            if pending.count > 15 { menu.addItem(info(trn(pending.count - 15, "… et %d autre", "… et %d autres"))) }
            menu.addItem(.separator())
            // Masqué à 0 (tout est utilisé) : une entrée toujours grisée n'apporte rien.
            let free = pending.filter { !$0.inUse }.count
            if free > 0 {
                menu.addItem(action(tr("Mettre à jour les paquets non utilisés (%d)", free)) {
                    AppModel.shared.upgrade(.allExceptInUse)
                })
            }
            menu.addItem(action(tr("Tout mettre à jour (%d)", pending.count)) {
                UpgradeConfirmation.upgradeAskingIfNeeded(.all)
            })
        }

        // Pas de raccourcis ici : quand Brasseur n'est pas l'app active, macOS ne lui transmet pas
        // les touches tapées dans ce menu, et le raccourci affiché ne ferait rien.
        menu.addItem(.separator())
        let check = action(tr("Rechercher les mises à jour")) { AppModel.shared.checkForUpdates() }
        check.isEnabled = model.isOnline   // grisé hors ligne, comme dans la fenêtre (la raison est en haut du menu)
        menu.addItem(check)
        if model.isBusy {
            menu.addItem(action(tr("Arrêter les opérations")) { AppModel.shared.cancelAll() })
        }
        menu.addItem(.separator())
        menu.addItem(action(tr("Ouvrir Brasseur")) { AppDelegate.showMainWindow() })
        menu.addItem(action(tr("À propos de Brasseur")) { AppDelegate.showAbout() })
        menu.addItem(action(tr("Réglages…")) { AppDelegate.showSettings() })
        menu.addItem(action(tr("Quitter Brasseur")) { NSApp.terminate(nil) })
    }

    /// Mêmes étiquettes que dans la fenêtre, pour savoir pourquoi un paquet n'est pas mis à jour seul.
    private func suffix(_ p: BrewPackage) -> String {
        var tags: [String] = []
        if model.activeIDs.contains(p.id) { tags.append(tr("en cours")) }
        else if model.queuedIDs.contains(p.id) { tags.append(tr("en attente")) }
        if p.inUse { tags.append(tr("utilisé")) }
        if p.needsAdmin { tags.append(tr("admin")) }
        return tags.map { "  · " + $0 }.joined()
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ handler: @escaping @MainActor () -> Void) -> NSMenuItem {
        ClosureMenuItem(title: title, handler: handler)
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    @objc private func run() { MainActor.assumeIsolated { handler() } }
}
