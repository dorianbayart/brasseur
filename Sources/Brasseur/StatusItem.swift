import AppKit
import Combine
import SwiftUI

/// Icône de la barre des menus : le menu s'ouvre à l'appui, sans délai, comme les autres icônes de macOS.
/// Le menu est reconstruit à chaque ouverture, puis suit l'état de Brasseur tant qu'il reste ouvert.
/// La fenêtre s'ouvre par l'entrée « Ouvrir Brasseur » du menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private static let mugSide: CGFloat = 18
    private static let maxRows = 15

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let mug = BeerMugView(side: StatusItemController.mugSide, compact: true)
    private let menu = NSMenu()
    private let store = MenuStore(.shared)
    private var observation: AnyCancellable?
    private var refreshScheduled = false
    private var model: AppModel { AppModel.shared }

    // Lignes du menu ouvert.
    private var isOpen = false
    private var rows: [String: NSMenuItem] = [:]
    private var cardItem = NSMenuItem()
    private var moreItem = NSMenuItem()
    private var rowsSeparator = NSMenuItem.separator()
    private var freeItem = NSMenuItem()
    private var allItem = NSMenuItem()
    private var checkItem = NSMenuItem()
    private var stopItem = NSMenuItem()
    private var actionsSeparator = NSMenuItem.separator()
    private var handoverItem = NSMenuItem()
    private var handoverSeparator = NSMenuItem.separator()
    /// Dernière ligne choisie, et quand elle a cessé de l'être (voir pressReturn).
    private var lastHighlight: (item: NSMenuItem, until: Date?)?

    override init() {
        super.init()
        if let button = item.button {
            // Image vide : elle réserve la place de la chope, dessinée par-dessus en calques animés.
            button.image = NSImage(size: NSSize(width: Self.mugSide, height: Self.mugSide))
            button.imagePosition = .imageOnly
            button.addSubview(mug)
            button.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: button, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeMug() }
            }
        }
        menu.autoenablesItems = false
        menu.delegate = self
        menu.minimumWidth = 340
        item.menu = menu
        // objectWillChange précède la modification : la mise à jour se fait au tour suivant de la boucle,
        // une seule fois pour toutes les modifications d'un même tour (une file qui avance en publie plusieurs).
        observation = model.objectWillChange.sink { [weak self] _ in
            guard let self, !self.refreshScheduled else { return }
            self.refreshScheduled = true
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.refreshScheduled = false
                    self.refresh()
                }
            }
        }
        refresh()
    }

    private func refresh() {
        let card = CardState(model)
        if store.card != card { store.card = card }
        refreshButton(card)
        if isOpen { syncMenu() }
    }

    // MARK: Icône

    private func refreshButton(_ card: CardState) {
        guard let button = item.button else { return }
        // Au repos, la chope reste pleine : jamais vide pour dire qu'il y a quelque chose à faire.
        // Des mises à jour attendent : le nombre se pose sur son coin. Un échec y met le point orange
        // à la place du nombre ; hors ligne, la chope est barrée. Pendant le travail, elle se remplit.
        let count = model.pendingCount
        var state = card.mug
        var badge: MugBadge?
        if state.mark != .none { state.level = 1 }
        if card.tone == .neutral, state.mark == .none, count > 0 {
            state.level = 1
            badge = MugBadge(text: BadgeColor.text(count), color: model.badgeColor)
        }
        if mug.amber != model.amberMug || mug.state != state || mug.badge != badge {
            mug.amber = model.amberMug
            mug.state = state
            mug.badge = badge
            let width = Self.mugSide + mug.badgeOverflow
            if button.image?.size.width != width {
                button.image = NSImage(size: NSSize(width: width, height: Self.mugSide))
            }
            // Sur les autres écrans, macOS montre une copie figée de l'icône, refaite seulement quand
            // le bouton se redessine : changer ses calques ne suffit pas.
            button.needsDisplay = true
        }
        placeMug()
        let summary = [card.title, card.detail].filter { !$0.isEmpty }.joined(separator: ", ")
        if button.toolTip != summary { button.toolTip = summary }
        // VoiceOver lit l'état, pas seulement le nom de l'app : « Brasseur, 4 mises à jour disponibles ».
        let label = "Brasseur, " + summary
        if button.accessibilityLabel() != label { button.setAccessibilityLabel(label) }
    }

    /// La chope se pose sur la place de l'image du bouton, à gauche : la pastille déborde à droite.
    private func placeMug() {
        guard let button = item.button, let cell = button.cell as? NSButtonCell else { return }
        let place = cell.imageRect(forBounds: button.bounds)
        let origin = NSPoint(x: place.minX, y: place.midY - Self.mugSide / 2)
        if mug.frame.origin != origin { mug.setFrameOrigin(origin) }
    }

    // MARK: Menu

    /// Appelé juste avant l'ouverture du menu.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        rows = [:]
        lastHighlight = nil
        store.highlighted = nil
        store.packages = []
        store.card = CardState(model)   // « il y a 5 minutes » : à l'heure de l'ouverture

        cardItem = NSMenuItem(title: store.card.title, action: #selector(runCardAction), keyEquivalent: "")
        cardItem.target = self
        let card = NSHostingView(rootView: MenuCard(store: store) { [weak self] in self?.perform($0) })
        fit(card, height: MenuCard.height)
        cardItem.view = card
        menu.addItem(cardItem)

        moreItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        moreItem.isEnabled = false
        menu.addItem(moreItem)
        rowsSeparator = .separator()
        menu.addItem(rowsSeparator)

        // Les raccourcis sont ceux du menu Brew. Menu ouvert, macOS les transmet à Brasseur même s'il n'est pas
        // l'app active ; une action passée dans le bouton de la carte garde le sien par sa ligne masquée.
        freeItem = action("", "arrow.down.circle", key: "u", [.command, .shift]) { AppModel.shared.upgrade(.allExceptInUse) }
        menu.addItem(freeItem)
        allItem = action("", "square.and.arrow.down") { UpgradeConfirmation.upgradeAskingIfNeeded(.all) }
        menu.addItem(allItem)
        checkItem = action(tr("Rechercher les mises à jour"), "arrow.triangle.2.circlepath", key: "r") { AppModel.shared.checkForUpdates() }
        menu.addItem(checkItem)
        stopItem = action(tr("Arrêter les opérations"), "stop.circle", key: ".") { AppModel.shared.cancelAll() }
        stopItem.isHidden = true
        menu.addItem(stopItem)
        actionsSeparator = .separator()
        menu.addItem(actionsSeparator)
        // Ouvre la liste sans rien lancer : c'est là qu'on voit quelle app va avec quel cask.
        handoverItem = action("", "tray.and.arrow.down") {
            WindowState.shared.section = .handover
            AppDelegate.showMainWindow()
        }
        menu.addItem(handoverItem)
        handoverSeparator = .separator()
        menu.addItem(handoverSeparator)

        menu.addItem(action(tr("Ouvrir Brasseur"), "macwindow", key: "o") { AppDelegate.showMainWindow() })
        menu.addItem(action(tr("Réglages…"), "gearshape", key: ",") { AppDelegate.showSettings() })
        menu.addItem(action(tr("À propos de Brasseur"), "info.circle") { AppDelegate.showAbout() })
        menu.addItem(action(tr("Quitter Brasseur"), "power", key: "q") { NSApp.terminate(nil) })

        // Entrée ne déclenche pas une ligne dessinée par une vue : cette ligne masquée la reçoit et la transmet.
        let enter = NSMenuItem(title: "", action: #selector(pressReturn), keyEquivalent: "\r")
        enter.keyEquivalentModifierMask = []
        enter.target = self
        enter.isHidden = true
        enter.allowsKeyEquivalentWhenHidden = true
        menu.addItem(enter)

        syncMenu()
    }

    func menuWillOpen(_ menu: NSMenu) { isOpen = true }
    func menuDidClose(_ menu: NSMenu) { isOpen = false }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        if let item {
            lastHighlight = (item, nil)
        } else {
            lastHighlight?.until = Date()
        }
        store.highlighted = rows.first { $0.value === item }?.key
            ?? (item === cardItem && keyboardIsLatest ? MenuCard.id : nil)
    }

    /// Accorde les lignes du menu avec l'état du moment. Une ligne affichée ne disparaît pas sous le pointeur :
    /// un paquet mis à jour reste en place, avec sa pastille verte, jusqu'à la fermeture du menu.
    private func syncMenu() {
        let pending = model.pendingPackages
        let listed = pending + model.waitingPackages
        var shown: [MenuPackage] = store.packages.compactMap { row in
            guard let now = model.installedPackage(row.package.kind, row.package.name), !model.isIgnored(now) else { return nil }
            var package = now
            if !now.outdated { package.latestVersion = row.package.latestVersion }
            return MenuPackage(package: package, tags: tags(now))
        }
        for p in listed where shown.count < Self.maxRows && !shown.contains(where: { $0.id == p.id }) {
            shown.append(MenuPackage(package: p, tags: tags(p)))
        }
        if store.packages != shown { store.packages = shown }

        for (id, row) in rows where !shown.contains(where: { $0.id == id }) {
            menu.removeItem(row)
            rows[id] = nil
        }
        for package in shown {
            let row = rows[package.id] ?? addRow(package)
            row.isEnabled = package.isSelectable
            let p = package.package
            row.toolTip = [p.versionChange, p.usageDescription, model.waits[p.id]?.help ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        }

        let busy = model.isBusy, card = store.card
        let hiddenCount = listed.filter { p in !shown.contains { $0.id == p.id } }.count
        moreItem.isHidden = hiddenCount == 0
        moreItem.title = trn(hiddenCount, "… et %d autre", "… et %d autres")
        cardItem.isEnabled = card.action != nil
        cardItem.title = card.title   // lu par VoiceOver

        // Masqué à 0 (tout est utilisé) : une entrée toujours grisée n'apporte rien.
        let free = pending.filter { !$0.inUse }.count
        setHidden(freeItem, busy || !model.isOnline || free == 0 || (free == pending.count && card.action == .upgradeAll))
        freeItem.title = tr("Mettre à jour les paquets non utilisés (%d)", free)
        freeItem.isEnabled = !busy && model.isOnline && free > 0
        // Seulement quand le bouton de la carte propose autre chose (après un échec, par exemple).
        setHidden(allItem, busy || !model.isOnline || pending.isEmpty || card.action == .upgradeAll)
        allItem.title = tr("Tout mettre à jour (%d)", pending.count)
        setHidden(checkItem, busy || card.action == .check)
        checkItem.isEnabled = model.isOnline && !busy   // grisé hors ligne, comme dans la fenêtre (la raison est dans la carte)
        stopItem.isEnabled = busy
        rowsSeparator.isHidden = shown.isEmpty
        actionsSeparator.isHidden = freeItem.isHidden && allItem.isHidden && checkItem.isHidden
        let handover = model.handoverApps.count
        setHidden(handoverItem, handover == 0)
        handoverSeparator.isHidden = handover == 0
        handoverItem.title = trn(handover, "%d app à confier à Homebrew…", "%d apps à confier à Homebrew…")
    }

    private func setHidden(_ item: NSMenuItem, _ hidden: Bool) {
        if item.isHidden != hidden { item.isHidden = hidden }
    }

    private func addRow(_ package: MenuPackage) -> NSMenuItem {
        let id = package.id
        let row = NSMenuItem(title: package.package.title, action: #selector(runRow), keyEquivalent: "")
        row.target = self
        row.representedObject = id
        let view = MenuRowView(rootView: MenuPackageRow(store: store, id: id))
        fit(view, height: MenuPackageRow.height)
        view.onClick = { [weak self] in self?.choose(id) }
        row.view = view
        menu.insertItem(row, at: menu.index(of: moreItem))
        rows[id] = row
        return row
    }

    private func fit<Content>(_ view: NSHostingView<Content>, height: CGFloat) {
        view.sizingOptions = []
        view.frame = NSRect(x: 0, y: 0, width: menu.minimumWidth, height: height)
        view.autoresizingMask = .width
    }

    private func tags(_ p: BrewPackage) -> [MenuPackage.Tag] {
        if let step = model.progress?.step(p.id) {
            switch step {
            case .installing: return [.running]
            case .done: return [.done]
            case .failed: return [.failed]
            case .waiting, .downloaded: return [model.progress?.current?.id == p.id ? .running : .queued]
            }
        }
        if !p.outdated { return [.done] }
        if model.activeIDs.contains(p.id) { return [.running] }
        if model.queuedIDs.contains(p.id) { return [.queued] }
        // Mêmes étiquettes que dans la fenêtre, pour savoir pourquoi un paquet n'est pas mis à jour seul.
        var tags: [MenuPackage.Tag] = model.failedPackages.contains { $0.id == p.id } ? [.failed] : []
        // Seule : « utilisé » ou « admin » ne compteront qu'une fois l'attente finie.
        if let wait = model.waits[p.id] { return tags + [.waiting(wait.remaining)] }
        if p.inUse { tags.append(.inUse) }
        if p.needsAdmin { tags.append(.admin) }
        return tags
    }

    // MARK: Actions

    private func action(_ title: String, _ symbol: String, key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
                        _ handler: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, handler: handler)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = modifiers
        item.allowsKeyEquivalentWhenHidden = !key.isEmpty
        return item
    }

    /// Un paquet utilisé (app ouverte, service, programme en cours) n'est jamais mis à jour
    /// sur un simple clic : une alerte dit ce qui sera fermé ou redémarré.
    private func choose(_ id: String) {
        guard store.packages.first(where: { $0.id == id })?.isSelectable == true else { return }
        closeThen { UpgradeConfirmation.upgradeAskingIfNeeded(.ids([id])) }
    }

    /// Bouton de la carte : le menu reste ouvert pour suivre la suite, sauf s'il faut poser une question.
    private func perform(_ action: CardState.Action) {
        switch action {
        case .check: model.checkForUpdates()
        case .stop: model.cancelAll()
        case .upgradeAll: upgrade(.all, packages: model.pendingPackages)
        case .retry(let ids): upgrade(.ids(ids), packages: model.failedPackages)
        }
    }

    private func upgrade(_ selection: AppModel.UpgradeSelection, packages: [BrewPackage]) {
        if packages.contains(where: { $0.kind == .cask && $0.needsAdmin }) || UpgradeConfirmation(selection) != nil {
            closeThen { UpgradeConfirmation.upgradeAskingIfNeeded(selection) }
        } else {
            model.upgrade(selection)
        }
    }

    /// Ferme le menu d'abord : une alerte ne peut pas s'afficher pendant qu'il est ouvert.
    private func closeThen(_ work: @escaping @MainActor () -> Void) {
        menu.cancelTracking()
        DispatchQueue.main.async { MainActor.assumeIsolated(work) }
    }

    @objc private func runCardAction() {
        if let action = store.card.action { perform(action) }
    }

    @objc private func runRow(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { choose(id) }
    }

    @objc private func pressReturn() {
        // Le menu retire la sélection juste avant d'envoyer Entrée ; plus ancienne, elle ne compte plus.
        guard let last = lastHighlight, last.until.map({ Date().timeIntervalSince($0) < 0.2 }) ?? true else { return }
        if last.item === cardItem {
            runCardAction()
        } else if let id = rows.first(where: { $0.value === last.item })?.key {
            choose(id)
        } else if last.item.isEnabled, menu.index(of: last.item) >= 0 {
            menu.performActionForItem(at: menu.index(of: last.item))
        }
    }

    /// La carte n'entoure son bouton que si elle est choisie avec les flèches, pas au passage du pointeur.
    private var keyboardIsLatest: Bool {
        func age(_ type: CGEventType) -> TimeInterval { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) }
        return age(.keyDown) < age(.mouseMoved)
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
