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
    private var servicesObservation: AnyCancellable?
    private var downloadObservation: AnyCancellable?
    private var refreshScheduled = false
    private var model: AppModel { AppModel.shared }

    // Lignes du menu ouvert.
    private var isOpen = false
    /// Lignes de paquets, toutes créées avant l'ouverture : la ligne n montre le n-ième paquet de store.packages,
    /// les autres sont masquées. Ajouter ou retirer une ligne pendant que le menu est ouvert abîme son dessin
    /// (macOS 26 : lignes en double, séparateurs en trop) ; en masquer ou en montrer ne pose pas de problème.
    private var rows: [NSMenuItem] = []
    private var cardItem = NSMenuItem()
    private var moreItem = NSMenuItem()
    private var rowsSeparator = NSMenuItem.separator()
    private var freeItem = NSMenuItem()
    private var allItem = NSMenuItem()
    private var checkItem = NSMenuItem()
    private var stopItem = NSMenuItem()
    private var actionsSeparator = NSMenuItem.separator()
    private var toolsItem = NSMenuItem()
    private var handoverItem = NSMenuItem()
    private var handoverSeparator = NSMenuItem.separator()
    private var servicesItem = NSMenuItem()
    private var servicesSeparator = NSMenuItem.separator()
    /// Lignes du sous-menu Services, par nom de formule, dans l'ordre affiché.
    private var serviceRows: [ServiceMenuRow] = []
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
        #if TOURNAGE
        Tournage.shared.attacher(item)
        Tournage.shared.carte = { [weak self] in self?.runCardAction() }
        #endif
        // objectWillChange précède la modification : la mise à jour se fait au tour suivant de la boucle,
        // une seule fois pour toutes les modifications d'un même tour (une file qui avance en publie plusieurs).
        observation = model.objectWillChange.sink { [weak self] _ in self?.scheduleRefresh() }
        downloadObservation = DownloadMeter.shared.objectWillChange.sink { [weak self] _ in self?.scheduleRefresh() }
        servicesObservation = ServicesModel.shared.objectWillChange.sink { [weak self] _ in self?.scheduleRefresh() }
        refresh()
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.refreshScheduled = false
                self.refresh()
            }
        }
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
        let summary = [card.title, card.detail.replacingOccurrences(of: "\n", with: ", ")].filter { !$0.isEmpty }.joined(separator: ", ")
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
        rows = []
        lastHighlight = nil
        MenuActionView.forgetHighlight()
        store.highlighted = nil
        store.packages = []
        store.card = CardState(model)   // « il y a 5 minutes » : à l'heure de l'ouverture

        cardItem = NSMenuItem(title: store.card.title, action: #selector(runCardAction), keyEquivalent: "")
        cardItem.target = self
        let card = NSHostingView(rootView: MenuCard(store: store) { [weak self] in self?.perform($0) })
        fit(card, height: MenuCard.height)
        cardItem.view = card
        menu.addItem(cardItem)

        rows = (0..<Self.maxRows).map(makeRow)
        for row in rows { menu.addItem(row) }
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
        toolsItem = action("", "wrench.and.screwdriver") { AppModel.shared.appleTools?.openUpdate() }
        menu.addItem(toolsItem)
        // Ouvre la liste sans rien lancer : c'est là qu'on voit quelle app va avec quel cask.
        handoverItem = action("", "tray.and.arrow.down") {
            WindowState.shared.section = .handover
            AppDelegate.showMainWindow()
        }
        menu.addItem(handoverItem)
        handoverSeparator = .separator()
        menu.addItem(handoverSeparator)
        // Les services des formules, chacun avec ses actions dans un sous-menu.
        servicesItem = NSMenuItem(title: tr("Services"), action: nil, keyEquivalent: "")
        servicesItem.setSymbol("gearshape.2")
        let servicesMenu = NSMenu()
        servicesMenu.autoenablesItems = false
        servicesItem.submenu = servicesMenu
        serviceRows = []
        menu.addItem(servicesItem)
        servicesSeparator = .separator()
        menu.addItem(servicesSeparator)
        // Un service a pu démarrer ou s'arrêter hors de Brasseur : relu à l'ouverture, le menu suit.
        if WindowState.shared.hasServices || !ServicesModel.shared.loaded { ServicesModel.shared.refresh() }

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
    // Pas d'oubli de l'action choisie ici : Entrée referme le menu avant d'arriver à pressReturn.
    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        syncToolTips()
    }

    /// Les info-bulles des paquets ne changent que menu fermé : changée pendant que le menu est ouvert,
    /// une info-bulle s'affiche aussitôt à côté de sa ligne, même sans le pointeur dessus.
    private func syncToolTips() {
        for (row, package) in zip(rows, store.packages) {
            let p = package.package
            let tip = [p.versionChange, p.usageDescription, model.waits[p.id]?.help ?? "",
                       model.heldPackages[p.id].map(AppModel.heldHelp) ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            if row.toolTip != tip { row.toolTip = tip }
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        // Retour dans le menu principal : l'action d'un service choisie avant ne reçoit plus Entrée.
        if let item, item !== servicesItem { MenuActionView.forgetHighlight() }
        if let item {
            lastHighlight = (item, nil)
        } else {
            lastHighlight?.until = Date()
        }
        store.highlighted = packageID(of: item)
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

        for (index, row) in rows.enumerated() {
            guard index < shown.count else { setHidden(row, true); continue }
            let package = shown[index]
            if row.representedObject as? String != package.id {
                row.representedObject = package.id
                row.title = package.package.title
                row.toolTip = nil   // celle d'un autre paquet ; la bonne revient menu fermé
            }
            row.isEnabled = package.isSelectable
            setHidden(row, false)
        }
        // Un paquet retiré de la liste fait remonter les suivants : la ligne sous le pointeur en montre un autre.
        if isOpen, let id = packageID(of: menu.highlightedItem), store.highlighted != id { store.highlighted = id }
        if !isOpen { syncToolTips() }

        let busy = model.isBusy, card = store.card
        let hiddenCount = listed.filter { p in !shown.contains { $0.id == p.id } }.count
        moreItem.isHidden = hiddenCount == 0
        moreItem.title = trn(hiddenCount, "… et %d autre", "… et %d autres")
        cardItem.isEnabled = card.action != nil
        cardItem.title = card.title   // lu par VoiceOver

        // Masqué à 0 (tout est utilisé) : une entrée toujours grisée n'apporte rien.
        let free = model.freePackages.count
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
        setHidden(toolsItem, model.appleTools == nil)
        toolsItem.title = model.appleTools?.actionLabel ?? ""
        handoverSeparator.isHidden = handover == 0 && model.appleTools == nil
        handoverItem.title = trn(handover, "%d app à confier à Homebrew…", "%d apps à confier à Homebrew…")
        syncServices()
    }

    // MARK: Services

    /// Accorde la ligne Services et son sous-menu avec l'état des services. Les lignes sont modifiées sur place :
    /// un sous-menu ouvert ne se referme pas quand un service change d'état.
    private func syncServices() {
        let services = ServicesModel.shared
        let list = services.services
        setHidden(servicesItem, list.isEmpty)
        servicesSeparator.isHidden = list.isEmpty
        guard !list.isEmpty, let submenu = servicesItem.submenu else { return }
        let running = services.runningCount
        let subtitle = running == 0 ? tr("aucun en marche") : tr("%d en marche", running)
        if servicesItem.subtitle != subtitle { servicesItem.subtitle = subtitle }

        if serviceRows.map(\.name) != list.map(\.name) {
            submenu.removeAllItems()
            serviceRows = list.map { ServiceMenuRow(name: $0.name) }
            for row in serviceRows { submenu.addItem(row.item) }
            submenu.addItem(.separator())
            submenu.addItem(action(tr("Gérer les services…"), "gearshape.2") {
                WindowState.shared.section = .services
                AppDelegate.showMainWindow()
            })
        }
        for (row, service) in zip(serviceRows, list) { row.update(service, busy: services.busy[service.name], locked: services.isLocked(service)) }
    }

    private func setHidden(_ item: NSMenuItem, _ hidden: Bool) {
        if item.isHidden != hidden { item.isHidden = hidden }
    }

    private func makeRow(_ index: Int) -> NSMenuItem {
        let row = NSMenuItem(title: "", action: #selector(runRow), keyEquivalent: "")
        row.target = self
        row.isHidden = true
        let view = MenuRowView(rootView: MenuPackageRow(store: store, index: index))
        fit(view, height: MenuPackageRow.height)
        view.onClick = { [weak self, weak row] in if let row { self?.runRow(row) } }
        row.view = view
        return row
    }

    /// Paquet montré par cette ligne, ou nil si ce n'est pas une ligne de paquet.
    private func packageID(of item: NSMenuItem?) -> String? {
        rows.first { $0 === item && !$0.isHidden }?.representedObject as? String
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
        if let cause = model.heldPackages[p.id] { tags.append(.held(cause.title)) }
        if p.inUse { tags.append(.inUse) }
        if p.needsAdmin { tags.append(.admin) }
        return tags
    }

    // MARK: Actions

    private func action(_ title: String, _ symbol: String, key: String = "", _ modifiers: NSEvent.ModifierFlags = .command,
                        _ handler: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, handler: handler)
        item.setSymbol(symbol)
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
        // Entrée sur une action de service (sous-menu) : elle arrive ici, à la ligne masquée du menu principal.
        if let action = MenuActionView.recentlyHighlighted {
            action.activate()
            return
        }
        // Le menu retire la sélection juste avant d'envoyer Entrée ; plus ancienne, elle ne compte plus.
        guard let last = lastHighlight, last.until.map({ Date().timeIntervalSince($0) < 0.2 }) ?? true else { return }
        if last.item === cardItem {
            runCardAction()
        } else if let id = packageID(of: last.item) {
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

private extension NSMenuItem {
    /// Icône d'une ligne du menu : toujours passer par ici, sinon macOS 27 la masque.
    func setSymbol(_ name: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        keepImageVisible()
    }

    /// macOS 27 masque les symboles des menus, sauf si l'app demande à les garder. Sans effet avant.
    /// Réglage absent du SDK 26, d'où l'accès par son nom (1 : NSMenuItemImageVisibilityVisible).
    func keepImageVisible() {
        if responds(to: NSSelectorFromString("setPreferredImageVisibility:")) {
            setValue(1, forKey: "preferredImageVisibility")
        }
    }
}

/// Un service dans le sous-menu Services : son nom, son état et ses ports, et ses actions dans un sous-menu.
/// Aucune info-bulle dans ces menus : elle se posait sur le sous-menu d'actions et le cachait.
/// Démarrer, Arrêter, Redémarrer et la case de lancement sont des lignes dessinées par Brasseur : un clic ne
/// ferme pas le menu, pour enchaîner « Arrêter » puis décocher le lancement sans tout rouvrir.
@MainActor
private final class ServiceMenuRow {
    let name: String
    let item: NSMenuItem
    private let start = MenuActionView(symbol: "play")
    private let stop = MenuActionView(symbol: "stop")
    private let restart = MenuActionView(symbol: "arrow.clockwise")
    private let launch = MenuActionView(symbol: nil)
    private let launchSeparator = NSMenuItem.separator()
    private let log: NSMenuItem
    private let reveal: NSMenuItem

    init(name: String) {
        self.name = name
        item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        item.keepImageVisible()   // la pastille de l'état
        // L'action est lue au moment du clic : l'état a pu changer depuis l'ouverture du menu.
        // Un service système demande le mot de passe : sa fenêtre ne s'affiche pas tant que le menu est ouvert.
        func perform(_ action: @escaping @MainActor (BrewService) -> ServiceAction?) -> @MainActor (MenuActionView) -> Void {
            { view in
                let services = ServicesModel.shared
                guard let service = services.service(name), let chosen = action(service) else { return }
                if service.system {
                    view.closeMenu()
                    DispatchQueue.main.async { MainActor.assumeIsolated { services.perform(chosen, on: service) } }
                } else {
                    services.perform(chosen, on: service)
                }
            }
        }
        start.title = tr("Démarrer")
        start.onActivate = perform { _ in .start }
        stop.title = tr("Arrêter")
        stop.onActivate = perform { _ in .stop }
        restart.title = tr("Redémarrer")
        restart.onActivate = perform { _ in .restart }
        launch.onActivate = perform { service in
            switch service.launchControl {
            case .none: return nil
            case .startAndLaunch: return .launchAtLogin
            case .toggle(let on): return on ? .noLaunchAtLogin : .launchAtLogin
            }
        }
        launch.title = tr("Lancer à l'ouverture de session")
        launch.reserveWidth(titles: [tr("Lancer à l'ouverture de session"), tr("Lancer au démarrage du Mac")],
                            subtitles: BrewService.launchNotes)
        log = ClosureMenuItem(title: tr("Voir le journal"), handler: {
            if let service = ServicesModel.shared.service(name) { ServicesModel.shared.openLog(service) }
        })
        reveal = ClosureMenuItem(title: tr("Afficher dans Brasseur"), handler: {
            WindowState.shared.section = .services
            ServicesModel.shared.revealed = name
            AppDelegate.showMainWindow()
        })
        log.setSymbol("doc.text")
        reveal.setSymbol("macwindow")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for entry in [start.item, stop.item, restart.item, launchSeparator, launch.item, .separator(), log, reveal] {
            submenu.addItem(entry)
        }
        item.submenu = submenu
    }

    func update(_ service: BrewService, busy: ServiceAction?, locked: Bool) {
        let subtitle = busy?.progress ?? service.summary
        if item.subtitle != subtitle { item.subtitle = subtitle }
        item.image = Self.dot(service, busy: busy != nil)
        item.setAccessibilityLabel("\(service.name), \(subtitle)")

        setHidden(start.item, service.loaded)
        setHidden(stop.item, !service.loaded)
        setHidden(restart.item, !service.loaded)
        for view in [start, stop, restart, launch] { view.enabled = !locked }

        switch service.launchControl {
        case .none:
            setHidden(launch.item, true)
        case .startAndLaunch:
            setHidden(launch.item, false)
            launch.title = service.launchSettingLabel
            launch.checked = false
            launch.subtitle = service.launchNote
        case .toggle(let on):
            setHidden(launch.item, false)
            launch.title = service.launchSettingLabel
            launch.checked = on
            launch.subtitle = service.launchNote
        }
        launchSeparator.isHidden = launch.item.isHidden
        setHidden(log, service.logFiles.isEmpty)
    }

    private func setHidden(_ item: NSMenuItem, _ hidden: Bool) {
        if item.isHidden != hidden { item.isHidden = hidden }
    }

    /// Pastille de couleur : violet quand il tourne (la couleur de ce qui tourne sur le Mac), orange en erreur,
    /// bleu pendant une opération, gris sinon.
    private static func dot(_ service: BrewService, busy: Bool) -> NSImage? {
        let color: NSColor
        if busy { color = .systemBlue }
        else if service.isRunning { color = .systemPurple }
        else if case .failed = service.state { color = .systemOrange }
        else { color = .tertiaryLabelColor }
        let config = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

/// Ligne de menu dessinée par Brasseur, qui ne ferme pas le menu quand on la choisit (voir ServiceMenuRow).
/// Elle reprend la disposition des lignes de macOS : coche, symbole, titre, et sous-titre facultatif.
@MainActor
final class MenuActionView: NSView {
    let item = NSMenuItem()
    var title = "" { didSet { if title != oldValue { refresh() } } }
    var subtitle: String? { didSet { if subtitle != oldValue { refresh() } } }
    var checked = false { didSet { if checked != oldValue { refresh() } } }
    var enabled = true {
        didSet {
            guard enabled != oldValue else { return }
            item.isEnabled = enabled
            refresh()
        }
    }
    var onActivate: ((MenuActionView) -> Void)?
    private let symbol: String?
    /// Dernière action choisie, et quand elle a cessé de l'être : le menu retire la sélection juste avant
    /// d'envoyer Entrée (comme pour les lignes de paquets, voir pressReturn).
    private static var lastHighlight: (view: MenuActionView, until: Date?)?

    static func forgetHighlight() { lastHighlight = nil }

    static var recentlyHighlighted: MenuActionView? {
        guard let last = lastHighlight, last.until.map({ Date().timeIntervalSince($0) < 0.2 }) ?? true else { return nil }
        return last.view
    }
    /// Largeur réservée pour les autres textes que la ligne pourra prendre, menu ouvert.
    private var reservedWidth: CGFloat = 0

    /// Marges des lignes de macOS (mesurées sur les lignes voisines) : coche centrée à 10 points, symbole à 21, texte à 36.
    private static let checkCenter: CGFloat = 10
    private static let symbolCenter: CGFloat = 21
    private static let textLeft: CGFloat = 36
    private static let trailing: CGFloat = 20
    private static let inset: CGFloat = 5
    private static var titleFont: NSFont { .menuFont(ofSize: 0) }
    private static var subtitleFont: NSFont { .menuFont(ofSize: NSFont.smallSystemFontSize) }

    init(symbol: String?) {
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        autoresizingMask = .width
        item.view = self
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    func reserveWidth(titles: [String], subtitles: [String]) {
        reservedWidth = max(titles.map { Self.width($0, Self.titleFont) }.max() ?? 0,
                            subtitles.map { Self.width($0, Self.subtitleFont) }.max() ?? 0)
        refresh()
    }

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func refresh() {
        let text = max(Self.width(title, Self.titleFont), subtitle.map { Self.width($0, Self.subtitleFont) } ?? 0, reservedWidth)
        let size = NSSize(width: Self.textLeft + text + Self.trailing, height: subtitle == nil ? 24 : 38)
        if frame.size != size { setFrameSize(size) }
        setAccessibilityLabel([title, subtitle].compactMap { $0 }.joined(separator: ", "))
        setAccessibilityValue(checked ? tr("coché") : nil)
        setAccessibilityEnabled(enabled)
        needsDisplay = true
    }

    /// Ferme tout le menu (la barre des menus comprise), avant d'afficher une fenêtre.
    func closeMenu() {
        var menu = enclosingMenuItem?.menu
        while let parent = menu?.supermenu { menu = parent }
        menu?.cancelTracking()
    }

    func activate() {
        guard enabled else { return }
        onActivate?(self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        activate()
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = enabled && (enclosingMenuItem?.isHighlighted ?? false)
        if highlighted {
            Self.lastHighlight = (self, nil)
        } else if let last = Self.lastHighlight, last.view === self, last.until == nil {
            Self.lastHighlight = (self, Date())
        }
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: Self.inset, dy: 0), xRadius: 7, yRadius: 7).fill()
        }
        let color: NSColor = !enabled ? .tertiaryLabelColor : highlighted ? .selectedMenuItemTextColor : .labelColor
        let secondary: NSColor = !enabled ? .tertiaryLabelColor : highlighted ? .selectedMenuItemTextColor.withAlphaComponent(0.8) : .secondaryLabelColor

        let titleHeight = Self.titleFont.boundingRectForFont.height
        let titleY: CGFloat
        if let subtitle {
            let subtitleSize = (subtitle as NSString).size(withAttributes: [.font: Self.subtitleFont])
            let total = titleHeight + subtitleSize.height - 2
            titleY = (bounds.height + total) / 2 - titleHeight
            (subtitle as NSString).draw(at: NSPoint(x: Self.textLeft, y: titleY - subtitleSize.height + 2),
                                        withAttributes: [.font: Self.subtitleFont, .foregroundColor: secondary])
        } else {
            titleY = (bounds.height - titleHeight) / 2
        }
        (title as NSString).draw(at: NSPoint(x: Self.textLeft, y: titleY),
                                 withAttributes: [.font: Self.titleFont, .foregroundColor: color])

        let lineCenter = titleY + titleHeight / 2
        // Sans symbole, la coche prend sa place : alignée sur les icônes des lignes voisines.
        if checked {
            drawSymbol("checkmark", center: symbol == nil ? Self.symbolCenter : Self.checkCenter, y: lineCenter,
                       color: color, weight: .semibold)
        }
        if let symbol { drawSymbol(symbol, center: Self.symbolCenter, y: lineCenter, color: color, weight: .regular) }
    }

    private func drawSymbol(_ name: String, center x: CGFloat, y: CGFloat, color: NSColor, weight: NSFont.Weight) {
        let config = NSImage.SymbolConfiguration(pointSize: Self.titleFont.pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let size = image.size
        image.draw(in: NSRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height))
    }

    override var isFlipped: Bool { false }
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
