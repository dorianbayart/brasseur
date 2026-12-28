import AppKit
import SwiftUI

/// Demande de confirmation avant une action sensible.
struct PendingAction: Identifiable {
    enum Kind {
        case upgrade(UpgradeConfirmation)
        case uninstall(BrewPackage)
    }
    let id = UUID()
    let kind: Kind

    /// Lance la mise à jour tout de suite si elle ne dérange rien d'utilisé ;
    /// sinon renvoie la confirmation à afficher.
    @MainActor static func upgradeOrConfirm(_ selection: AppModel.UpgradeSelection) -> PendingAction? {
        guard let confirmation = UpgradeConfirmation(selection) else {
            AppModel.shared.upgrade(selection)
            return nil
        }
        return PendingAction(kind: .upgrade(confirmation))
    }
}

/// Confirmation avant une mise à jour qui fermerait des apps ouvertes, redémarrerait des services
/// remplacerait des programmes en cours, ou risquerait de casser une formule. Mêmes textes dans la fenêtre et dans les menus.
struct UpgradeConfirmation {
    let selection: AppModel.UpgradeSelection
    /// La même mise à jour sans les paquets utilisés, et son nombre de paquets.
    let safeSelection: AppModel.UpgradeSelection
    let safeCount: Int
    /// Les paquets utilisés montrés dans la confirmation : les seuls que la mise à jour pourra déranger.
    let approvedInUse: Set<String>
    let title: String
    let message: String
    let confirmLabel: String

    /// nil quand rien d'utilisé n'est dérangé : pas besoin de demander.
    @MainActor init?(_ selection: AppModel.UpgradeSelection) {
        let model = AppModel.shared
        let impact = model.inUseImpact(of: selection)
        // Formules liées : celles qui viennent avec et que la personne n'a pas choisies, et celles, épinglées, qui risquent de casser.
        var ids = Set<String>()
        if case .ids(let chosen) = selection { ids = chosen }
        let broken = model.breakages(updating: ids)
        let rescued = model.rescued(updating: ids).filter { $0.formula.inUse || model.isIgnored($0.formula) }
        guard !impact.affected.isEmpty || !broken.isEmpty || !rescued.isEmpty else { return nil }
        if !broken.isEmpty {
            // L'accord porte aussi sur les paquets utilisés que cette mise à jour-là dérangerait.
            let anyway = AppModel.UpgradeSelection.idsAnyway(ids)
            let affected = model.inUseImpact(of: anyway).affected
            self.selection = anyway
            safeSelection = impact.safe
            safeCount = impact.safeCount
            approvedInUse = Set(affected.map(\.id))
            title = tr("Mettre à jour %@ risque de casser %@", Self.names(broken.map(\.dependency)), Self.names(broken.map(\.formula)))
            message = Self.message(broken.map {
                tr("%@ est épinglé : il garde sa version, et risque de ne plus démarrer avec la nouvelle version de %@ (%@).",
                   $0.formula.title, $0.dependency.title, $0.compatibility)
            } + Self.together(rescued) + affected.map { Self.line($0, model.inUseEffect($0)) })
            confirmLabel = tr("Mettre à jour quand même")
            return
        }
        self.selection = selection
        safeSelection = impact.safe
        safeCount = impact.safeCount
        approvedInUse = Set(impact.affected.map(\.id))

        let effects = impact.affected.map { ($0, model.inUseEffect($0)) }
        if !rescued.isEmpty {
            title = tr("Mettre à jour %@ en même temps ?", Self.names(rescued.map(\.formula)))
        } else if impact.total == 1, let p = impact.affected.first {
            title = tr("Mettre à jour %@ ?", p.title)
        } else {
            title = trn(impact.affected.count, "Un des paquets à mettre à jour est utilisé en ce moment",
                        "%d paquets à mettre à jour sont utilisés en ce moment")
        }

        message = Self.message(Self.together(rescued) + effects.map { Self.line($0.0, $0.1) })

        let services = effects.filter { $0.1 == .restartsService }.count
        if effects.contains(where: { $0.1 == .closesApp }) {
            confirmLabel = tr("Fermer, mettre à jour et relancer")
        } else if services > 0 {
            confirmLabel = trn(services, "Mettre à jour et redémarrer le service", "Mettre à jour et redémarrer les services")
        } else {
            confirmLabel = rescued.isEmpty ? tr("Mettre à jour quand même") : tr("Mettre à jour ensemble")
        }
    }

    /// Ce que la mise à jour fait à un paquet utilisé.
    @MainActor private static func line(_ p: BrewPackage, _ effect: AppModel.InUseEffect?) -> String {
        switch effect {
        case .closesApp: return tr("%@ : l'app sera fermée puis relancée.", p.title)
        case .restartsService: return tr("%@ : le service sera redémarré.", p.title)
        case .replacedWhileRunning, nil: return tr("%@ est utilisé en ce moment (%@).", p.title, p.usageDescription)
        }
    }

    /// Pourquoi des formules qu'on n'a pas choisies sont mises à jour aussi : une phrase par formule.
    @MainActor private static func together(_ rescued: [LinkedUpgrades.Breakage]) -> [String] {
        var seen = Set<String>()
        return rescued.filter { seen.insert($0.formula.id).inserted }.map {
            let text = tr("%@ doit être mis à jour en même temps que %@, sinon il risque de ne plus démarrer (%@).",
                          $0.formula.title, $0.dependency.title, $0.compatibility)
            return AppModel.shared.isIgnored($0.formula) ? text + " " + tr("Vous aviez choisi d'ignorer ses mises à jour.") : text
        }
    }

    /// « node, entrenous », sans répétition.
    private static func names(_ list: [BrewPackage]) -> String {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }.map(\.title).joined(separator: ", ")
    }

    /// Une ligne par app ou paquet dérangé, sans que le dialogue dépasse l'écran.
    static func message(_ lines: [String]) -> String {
        let shown = 8
        let more = lines.count > shown ? [trn(lines.count - shown, "… et %d autre", "… et %d autres")] : []
        return (lines.prefix(shown) + more).joined(separator: "\n")
    }

    /// Choix sûr, proposé seulement s'il reste quelque chose à mettre à jour sans les paquets utilisés.
    var safeLabel: String? {
        safeCount > 0 ? trn(safeCount, "Mettre à jour seulement l'autre paquet", "Mettre à jour seulement les %d autres paquets") : nil
    }

    /// Lance la mise à jour acceptée malgré les paquets utilisés montrés dans la confirmation.
    @MainActor func confirm() {
        AppModel.shared.upgrade(selection, approvedInUse: approvedInUse)
    }

    /// Pour les menus (barre des menus, menu Brew) : pas de vue SwiftUI à qui attacher un dialogue,
    /// d'où une alerte AppKit avec les mêmes choix. Sans paquet utilisé dérangé, la mise à jour part directement.
    /// Comme dans la fenêtre : Retour déclenche le choix sûr s'il existe, sinon rien ; Échap annule.
    @MainActor static func upgradeAskingIfNeeded(_ selection: AppModel.UpgradeSelection) {
        guard let confirmation = UpgradeConfirmation(selection) else {
            AppModel.shared.upgrade(selection)
            return
        }
        let alert = NSAlert()
        alert.messageText = confirmation.title
        alert.informativeText = confirmation.message
        var choices: [@MainActor () -> Void] = []
        if let safe = confirmation.safeLabel {
            alert.addButton(withTitle: safe)
            choices.append { AppModel.shared.upgrade(confirmation.safeSelection) }
        }
        let confirm = alert.addButton(withTitle: confirmation.confirmLabel)
        confirm.hasDestructiveAction = true
        // Premier bouton ajouté : NSAlert lui donne Retour. Fermer une app ne se fait pas sur un Retour machinal.
        if confirmation.safeLabel == nil { confirm.keyEquivalent = "" }
        choices.append { confirmation.confirm() }
        alert.addButton(withTitle: tr("Annuler")).keyEquivalent = "\u{1b}"
        NSApp.activate()
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        guard choices.indices.contains(index) else { return }
        choices[index]()
    }
}

struct UpdatesView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all, apps, formulae
        var id: Self { self }
        var label: String {
            switch self {
            case .all: return tr("Tout")
            case .apps: return tr("Apps")
            case .formulae: return tr("Formules")
            }
        }
    }

    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var ui = WindowState.shared
    @State private var selection = Set<String>()
    @State private var pending: PendingAction?
    @State private var filter: Filter = .all

    var body: some View {
        let outdated = model.outdatedPackages
        let rows = sorted(outdated.filter { p in
            switch filter {
            case .all: return true
            case .apps: return p.kind == .cask
            case .formulae: return p.kind == .formula
            }
        })
        let bulk = model.pendingPackages
        let waiting = model.waitingPackages.count
        // « Mettre à jour maintenant » demande plus de place, surtout en français.
        let buttonWidth = waiting > 0 ? max(92, UpgradeButton.nowWidth) : 92
        // Et le temps restant reste lisible, sauf à côté de l'inspecteur, qui le montre déjà.
        let stateWidth: CGFloat = waiting > 0 && !ui.inspectorVisible ? 108 : 40
        let free = model.freePackages
        let inUse = bulk.filter(\.inUse).count

        VStack(spacing: 0) {
            // Titre et boutons sur une ligne ; quand l'inspecteur ou une fenêtre étroite prend la place,
            // les boutons passent sous le titre au lieu de pousser la barre latérale.
            TitleAndActionsLayout {
                header(bulk: bulk.count, inUse: inUse)
                HStack(spacing: 12) { actions(bulk: bulk.count, free: free.count) }
            }
            .padding(16)

            HStack(spacing: 12) {
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Toggle(tr("Mise à jour automatique"), isOn: $model.autoUpgrade)
                    .toggleStyle(.checkbox)
                    .fixedSize()
                    .help(tr("Brasseur met à jour tout seul les paquets qui ne sont pas utilisés. Il ne touche pas aux paquets ignorés ou épinglés. Ceux qui demandent le mot de passe administrateur ne sont mis à jour que dans les 15 minutes qui suivent sa saisie."))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.bottom, 8)

            if !model.loaded {
                PackagesNotLoaded()
            } else if outdated.isEmpty {
                // Le titre dit déjà « Tout est à jour » : ici, seulement ce qui se passe ensuite.
                EmptyState(title: nil, systemImage: "checkmark.seal",
                           message: model.autoCheck
                               ? tr("Brasseur recherche les nouvelles versions tout seul.")
                               : tr("La recherche automatique des mises à jour est désactivée dans les réglages."))
            } else {
                // Le nom et la version d'abord : les colonnes secondaires ont une largeur maximale, la place
                // gagnée en agrandissant la fenêtre va au nom et à la version. Une seule colonne « Version »
                // (installée → disponible), comme dans Installés : la table tient à côté de l'inspecteur,
                // même dans la fenêtre la plus étroite. Quand l'inspecteur s'ouvre, toutes les colonnes rendent
                // autant de place : la version garde de quoi montrer « 161.0.1 → 162.0 » en entier.
                Table(rows, selection: $selection) {
                    TableColumn(tr("Nom")) { p in NameCell(package: p) }
                        .width(min: 140, ideal: 220)
                    TableColumn(tr("Version")) { p in VersionCell(package: p) }
                        .width(min: 130, ideal: 170, max: 240)
                    TableColumn(tr("Taille")) { p in SizeText(package: p) }
                        .width(min: 76, ideal: 80, max: 96)
                    TableColumn(tr("État")) { p in StatusBadges(package: p) }
                        .width(min: stateWidth, ideal: 130, max: 220)
                    TableColumn("") { p in UpgradeButton(package: p) { requestUpgrade(p) } }
                        .width(min: buttonWidth, ideal: buttonWidth + 8, max: buttonWidth + 18)
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    PackageMenu(ids: ids, pending: $pending, onUpgrade: requestUpgrade)
                } primaryAction: { ids in
                    // Double-clic ou Retour : afficher le détail de la ligne, jamais lancer la mise à jour.
                    selection = ids
                    if ids.count == 1 { ui.revealInspector() }
                }
            }
        }
        .inspector(isPresented: ui.inspectorBinding(hasItem: inspected != nil)) {
            Group {
                if let p = inspected {
                    PackageInspector(package: p, pending: $pending, onUpgrade: requestUpgrade)
                }
            }
            .brasseurInspectorWidth()
        }
        .onChange(of: selection.count == 1, initial: true) { _, one in ui.hasInspectedItem = one }
        .onChange(of: selection) { ui.selectionChanged() }
        .modifier(PackageConfirmations(pending: $pending))
    }

    /// Le paquet montré dans l'inspecteur : la ligne choisie, s'il n'y en a qu'une.
    private var inspected: BrewPackage? {
        guard selection.count == 1 else { return nil }
        return model.packages.first { $0.id == selection.first }
    }

    /// Nombre de mises à jour, puis ce qui ne sera pas mis à jour d'un coup.
    private func header(bulk: Int, inUse: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            // Même nombre que la barre des menus, le Dock et la barre latérale : les mises à jour
            // ignorées, épinglées ou en attente sont listées, mais comptées à part dans la phrase du dessous.
            // Avant la lecture des paquets, « Tout est à jour » serait faux : le nom de la section.
            Text(!model.loaded ? tr("Mises à jour")
                 : bulk == 0 ? model.nothingToInstallTitle
                 : trn(bulk, "%d mise à jour disponible", "%d mises à jour disponibles"))
                .font(.title2.weight(.semibold))
            let detail = summary(bulk: bulk, inUse: inUse)
            if !detail.isEmpty {
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }

    /// Boutons groupés. Une seule ligne choisie a déjà son bouton dans la table et dans l'inspecteur :
    /// « Mettre à jour la sélection » n'apparaît qu'à partir de deux.
    @ViewBuilder private func actions(bulk: Int, free: Int) -> some View {
        if selection.count > 1 {
            Button(tr("Mettre à jour la sélection (%d)", selection.count)) {
                pending = .upgradeOrConfirm(.ids(selection))
                if pending == nil { selection.removeAll() }
            }
        }
        // Masqué à 0 (tout est utilisé, ou rien à mettre à jour) : un bouton toujours grisé n'apporte rien.
        if free > 0 {
            Button(tr("Mettre à jour les paquets non utilisés (%d)", free)) { model.upgrade(.allExceptInUse) }
                .help(tr("Les apps ouvertes, les services démarrés et les programmes en cours ne sont pas mis à jour"))
        }
        // Rien à installer pour l'instant : chaque app en attente garde son propre bouton.
        if bulk > 0 || model.waitingPackages.isEmpty {
            Button(tr("Tout mettre à jour (%d)", bulk)) { pending = .upgradeOrConfirm(.all) }
                .buttonStyle(.borderedProminent)
                .disabled(bulk == 0)
                .help(model.quitAndRelaunch ? tr("Demande votre accord avant de fermer puis relancer une app ouverte")
                                            : tr("Les apps ouvertes ne sont pas mises à jour"))
        }
    }

    /// Les apps d'abord, puis les formules installées à la main, puis les dépendances ; à la fin, les apps
    /// qui attendent : il n'y a rien à y faire.
    private func sorted(_ list: [BrewPackage]) -> [BrewPackage] {
        func rank(_ p: BrewPackage) -> Int { model.waits[p.id] != nil ? 3 : p.kind == .cask ? 0 : (p.onRequest ? 1 : 2) }
        return list.sorted { a, b in
            rank(a) != rank(b) ? rank(a) < rank(b) : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Ce qui ne sera pas mis à jour d'un coup, en phrases courtes ; vide quand il n'y a rien à dire.
    private func summary(bulk: Int, inUse: Int) -> String {
        var parts: [String] = []
        if inUse > 0 {
            parts.append(trn(inUse, "%d paquet est utilisé en ce moment.", "%d paquets sont utilisés en ce moment."))
        }
        if let waitingSummary = model.waitingSummary { parts.append(waitingSummary) }
        if let heldSummary = model.heldSummary { parts.append(heldSummary) }
        let excluded = model.outdatedPackages.filter { $0.pinned || model.isIgnored($0) }.count
        if excluded > 0 {
            parts.append(trn(excluded, "La liste montre aussi %d paquet ignoré ou épinglé.",
                             "La liste montre aussi %d paquets ignorés ou épinglés."))
        }
        if parts.isEmpty && bulk > 0 { return tr("Aucun paquet n'est utilisé en ce moment.") }
        return parts.joined(separator: " ")
    }

    private func requestUpgrade(_ p: BrewPackage) {
        pending = .upgradeOrConfirm(.ids([p.id]))
    }
}

struct InstalledView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all, apps, formulae, inUse
        var id: Self { self }
        var label: String {
            switch self {
            case .all: return tr("Tout")
            case .apps: return tr("Apps")
            case .formulae: return tr("Formules")
            case .inUse: return tr("Utilisés")
            }
        }
    }

    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var ui = WindowState.shared
    @State private var filter: Filter = .all
    @State private var hideDependencies = true
    @State private var query = ""
    @FocusState private var queryFocused: Bool
    @State private var selection = Set<String>()
    @State private var pending: PendingAction?
    @State private var sortOrder = [KeyPathComparator(\BrewPackage.name, comparator: .localizedStandard)]

    var body: some View {
        let rows = model.packages.filter(matches).sorted(using: sortOrder)
        VStack(spacing: 0) {
            // Filtres et champ de recherche sur une ligne, ou sur deux quand la place manque.
            // Le champ est dans la section plutôt que dans la barre d'outils : les boutons de la barre
            // d'outils restent à la même place dans toutes les sections, comme dans Rechercher.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    filters
                    Spacer(minLength: 8)
                    count(rows.count)
                    searchField.frame(width: 220)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) { filters }
                    HStack(spacing: 12) {
                        searchField
                        count(rows.count)
                    }
                }
                // Fenêtre la plus étroite avec l'inspecteur ouvert (surtout en français).
                VStack(alignment: .leading, spacing: 8) {
                    picker
                    HStack(spacing: 12) {
                        dependenciesToggle
                        Spacer(minLength: 0)
                        count(rows.count)
                    }
                    searchField
                }
            }
            .modifier(CompactIdealWidth())
            .padding(12)

            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn(tr("Nom"), value: \.name, comparator: .localizedStandard) { p in NameCell(package: p) }
                    .width(min: 140, ideal: 220)
                TableColumn(tr("Type"), value: \.kindLabel) { p in
                    Text(p.kind.label).foregroundStyle(.secondary).lineLimit(1).help(p.kind.help)
                }
                .width(min: 56, ideal: 64, max: 84)
                TableColumn(tr("Version")) { p in VersionCell(package: p) }
                    .width(min: 130, ideal: 170, max: 260)
                TableColumn(tr("Taille"), value: \.sizeForSort) { p in SizeText(package: p) }
                    .width(min: 76, ideal: 80, max: 96)
                TableColumn(tr("État")) { p in StatusBadges(package: p) }
                    .width(min: 40, ideal: 130, max: 240)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                PackageMenu(ids: ids, pending: $pending, onUpgrade: requestUpgrade)
            } primaryAction: { ids in
                // Double-clic ou Retour : rouvrir l'inspecteur s'il a été masqué.
                selection = ids
                if ids.count == 1 { ui.revealInspector() }
            }
            // Par-dessus la table, qui garde sa place : lecture en cours, ou rien à montrer.
            .overlay { emptyState(rows.isEmpty) }
        }
        .inspector(isPresented: ui.inspectorBinding(hasItem: inspected != nil)) {
            Group {
                if let p = inspected {
                    PackageInspector(package: p, pending: $pending, onUpgrade: requestUpgrade)
                }
            }
            .brasseurInspectorWidth()
        }
        .onChange(of: selection.count == 1, initial: true) { _, one in ui.hasInspectedItem = one }
        .onChange(of: selection) { ui.selectionChanged() }
        .onChange(of: ui.searchFocusRequest) { queryFocused = true }
        .onAppear {
            // Option de lancement pour les tests : -selectPackage cask:nom (jamais enregistrée).
            if let id = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["selectPackage"] as? String {
                selection = [id]
            }
        }
        .modifier(PackageConfirmations(pending: $pending))
    }

    private var inspected: BrewPackage? {
        guard selection.count == 1 else { return nil }
        return model.packages.first { $0.id == selection.first }
    }

    @ViewBuilder private var filters: some View {
        picker
        dependenciesToggle
    }

    private var picker: some View {
        Picker("", selection: $filter) {
            ForEach(Filter.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private var dependenciesToggle: some View {
        Toggle(tr("Masquer les dépendances"), isOn: $hideDependencies).toggleStyle(.checkbox).fixedSize()
    }

    private var searchField: some View {
        SearchField(prompt: tr("Filtrer les paquets installés"), text: $query, focused: $queryFocused)
    }

    /// Table vide : pourquoi, plutôt qu'une table blanche.
    @ViewBuilder private func emptyState(_ isEmpty: Bool) -> some View {
        if !model.loaded {
            PackagesNotLoaded().background(.background)
        } else if isEmpty {
            Group {
                if !query.isEmpty {
                    EmptyState(title: tr("Aucun résultat pour « %@ »", query), systemImage: "magnifyingglass",
                               message: tr("Vérifiez l'orthographe ou essayez un autre mot."))
                } else if filter == .inUse {
                    EmptyState(title: nil, systemImage: "checkmark.circle",
                               message: tr("Aucun paquet n'est utilisé en ce moment."))
                } else {
                    EmptyState(title: nil, systemImage: "shippingbox",
                               message: tr("Aucun paquet installé dans cette catégorie."))
                }
            }
            .background(.background)
        }
    }

    private func count(_ n: Int) -> some View {
        HStack(spacing: 8) {
            Text(trn(n, "%d paquet", "%d paquets")).foregroundStyle(.secondary)
            Menu(tr("Liste d'apps")) { AppListCommands() }
                .menuStyle(.button)
                .fixedSize()
                .help(tr("Pour installer les mêmes apps sur un autre Mac"))
        }
        .fixedSize()
    }

    private func matches(_ p: BrewPackage) -> Bool {
        switch filter {
        case .all: break
        case .apps: if p.kind != .cask { return false }
        case .formulae: if p.kind != .formula { return false }
        case .inUse: if !p.inUse { return false }
        }
        if hideDependencies, p.isDependency, query.isEmpty, filter != .inUse { return false }
        if query.isEmpty { return true }
        return p.name.localizedCaseInsensitiveContains(query)
            || p.displayName.localizedCaseInsensitiveContains(query)
            || p.desc.localizedCaseInsensitiveContains(query)
    }

    private func requestUpgrade(_ p: BrewPackage) {
        pending = .upgradeOrConfirm(.ids([p.id]))
    }
}

/// Paquets pas encore lus : lecture en cours, ou impossible (la raison est dans le bandeau d'erreur,
/// au lieu d'une roue qui tournerait sans fin quand Homebrew n'est pas installé).
struct PackagesNotLoaded: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        if model.loadError != nil {
            EmptyState(title: tr("Impossible de lire les paquets"), systemImage: "exclamationmark.triangle",
                       message: tr("La raison est indiquée en haut de la fenêtre."))
        } else {
            ProgressView(tr("Lecture des paquets…")).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// À la place du bouton d'un paquet ou d'une app à confier : en cours, ou en attente dans la file.
struct QueueState: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var meter = DownloadMeter.shared
    let id: String

    var body: some View {
        if model.activeIDs.contains(id) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                // Seulement sur la ligne du paquet qui se télécharge.
                if model.progress?.downloadingID == id, let percent = meter.state?.percent {
                    Text(percent).monospacedDigit().foregroundStyle(.secondary).help(tr("Téléchargement"))
                } else {
                    Text(tr("En cours…")).foregroundStyle(.secondary)
                }
            }
        } else {
            Label(tr("En attente…"), systemImage: "clock").foregroundStyle(.secondary)
        }
    }
}

/// Bouton « Mettre à jour » qui suit l'état du paquet dans la file.
struct UpgradeButton: View {
    @ObservedObject private var model = AppModel.shared
    let package: BrewPackage
    /// Dans l'inspecteur : bouton principal, taille normale. Dans les tables : petit bouton discret.
    var prominent = false
    let action: () -> Void

    var body: some View {
        if model.isActiveOrQueued(package.id) {
            QueueState(id: package.id)
        } else if model.waits[package.id] != nil {
            upgradeNow
        } else if prominent {
            Button(tr("Mettre à jour"), action: action)
                .buttonStyle(.borderedProminent)
                .disabled(package.pinned)
                .accessibilityLabel(tr("Mettre à jour %@", package.title))
        } else {
            // Le nom du paquet pour VoiceOver : dans la liste des boutons, « Mettre à jour » seul ne dit pas lequel.
            Button(tr("Mettre à jour"), action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(package.pinned)
                .accessibilityLabel(tr("Mettre à jour %@", package.title))
        }
    }

    /// App qui attend la fin du délai : le bouton dit qu'il passe outre, et n'est jamais le bouton principal.
    private var upgradeNow: some View {
        Button(tr("Mettre à jour maintenant"), action: action)
            .buttonStyle(.bordered)
            .controlSize(prominent ? .regular : .small)
            .help(tr("Met à jour l'app sans attendre la fin du délai"))
            .accessibilityLabel(tr("Mettre à jour %@ maintenant", package.title))
    }

    /// Place de ce bouton dans une table : son texte et ses marges.
    static var nowWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        return ceil((tr("Mettre à jour maintenant") as NSString).size(withAttributes: [.font: font]).width) + 24
    }
}

struct NameCell: View {
    let icon: PackageIcon
    let title: String
    var identifier: String?
    let desc: String
    let help: String

    var body: some View {
        HStack(spacing: 8) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    // Le nom passe avant l'identifiant : c'est l'identifiant qui se coupe en premier.
                    Text(title).fontWeight(.medium).lineLimit(1).layoutPriority(1)
                    if let identifier {
                        Text(identifier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        // Une ligne de table se lit d'un trait : nom, identifiant, description.
        .accessibilityElement(children: .combine)
        // Après le regroupement : posée avant, l'info-bulle était reprise par chaque texte (lue trois fois).
        .help(help)
    }
}

extension NameCell {
    init(package: BrewPackage) {
        self.init(icon: package.icon, title: package.title,
                  identifier: package.displayName.isEmpty || package.displayName == package.name ? nil : package.name,
                  desc: package.desc, help: package.desc)
    }

    init(app: HandoverApp) {
        self.init(icon: PackageIcon(kind: .cask, appPath: app.path), title: app.title,
                  identifier: app.casks.map(\.token).joined(separator: ", "),
                  desc: app.casks.first?.desc ?? "", help: app.path)
    }
}

/// En-tête d'une section : le titre à gauche et les boutons à droite quand tout tient sur une ligne,
/// sinon les boutons sous le titre. Sa largeur idéale est celle de la version sur deux lignes :
/// une largeur idéale plus grande serait réclamée à la fenêtre, et l'inspecteur écraserait la barre latérale.
struct TitleAndActionsLayout: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let title = subviews[0], actions = subviews[1]
        let a = actions.sizeThatFits(.unspecified)
        if let width = proposal.width, width.isFinite, width > 0 {
            if fitsOnOneLine(width, title, a) {
                return CGSize(width: width, height: max(title.sizeThatFits(.unspecified).height, a.height))
            }
            let t = title.sizeThatFits(ProposedViewSize(width: width, height: nil))
            return CGSize(width: width, height: t.height + spacing + a.height)
        }
        // Taille idéale ou minimale : sur deux lignes, aussi étroite que les boutons. Sans bouton, une largeur
        // plancher : à largeur nulle, le titre se coupe lettre par lettre et étire la fenêtre au-delà de l'écran.
        let width = max(a.width, 200)
        let t = title.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: t.height + spacing + a.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let title = subviews[0], actions = subviews[1]
        let a = actions.sizeThatFits(.unspecified)
        if fitsOnOneLine(bounds.width, title, a) {
            title.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            actions.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
        } else {
            let t = title.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            title.place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading,
                        proposal: ProposedViewSize(width: bounds.width, height: t.height))
            actions.place(at: CGPoint(x: bounds.minX, y: bounds.minY + t.height + spacing), anchor: .topLeading,
                          proposal: .unspecified)
        }
    }

    private func fitsOnOneLine(_ width: CGFloat, _ title: LayoutSubview, _ actions: CGSize) -> Bool {
        title.sizeThatFits(.unspecified).width + spacing + actions.width <= width
    }
}

/// Annonce comme largeur idéale celle de la variante la plus compacte d'un ViewThatFits
/// (même raison que TitleAndActionsLayout) ; avec une vraie largeur, la meilleure variante est choisie.
struct CompactIdealWidth: ViewModifier {
    func body(content: Content) -> some View {
        CompactIdealLayout { content }
    }

    private struct CompactIdealLayout: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let view = subviews.first else { return .zero }
            if let width = proposal.width, width.isFinite, width > 0 { return view.sizeThatFits(proposal) }
            return view.sizeThatFits(ProposedViewSize(width: 0, height: proposal.height))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// Version dans une cellule de table : forme courte, coupée en fin si la colonne est étroite
/// (le début d'un numéro de version compte le plus), version complète dans l'info-bulle.
struct VersionText: View {
    let short: String
    let full: String

    var body: some View {
        Text(short)
            .monospacedDigit()
            .lineLimit(1)
            .truncationMode(.tail)
            .help(full)
    }
}

/// Version d'un paquet dans une table : « installée → disponible » quand une mise à jour attend,
/// sinon la version installée. Formes courtes (sans le numéro de build des casks), complètes en info-bulle.
struct VersionCell: View {
    let package: BrewPackage

    var body: some View {
        if package.outdated {
            let v = package.shortVersions
            VersionChange(installed: VersionText(short: v.installed, full: package.installedVersion),
                          latest: VersionText(short: v.latest, full: package.latestVersion))
        } else {
            VersionText(short: BrewPackage.shortVersion(package.installedVersion), full: package.installedVersion)
        }
    }
}

struct VersionChange: View {
    let installed: VersionText
    let latest: VersionText

    var body: some View {
        HStack(spacing: 4) {
            installed.foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
            // Graisse moyenne plutôt que bleu pour la nouvelle version
            // (bleu système 3,4:1 sur blanc, et invisible sur une ligne sélectionnée).
            latest.fontWeight(.medium)
        }
        // La flèche ne se lit pas : VoiceOver dit les deux versions avec leur rôle.
        .accessibilityRepresentation { Text(tr("Installée : %@. Disponible : %@.", installed.full, latest.full)) }
    }
}

/// Taille dans une cellule de table.
struct SizeText: View {
    let package: BrewPackage

    var body: some View {
        Text(package.formattedSize)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

/// Champ de recherche dans le contenu d'une section, à l'apparence du champ de recherche de macOS.
/// ⌘F y met le focus (voir WindowState.focusSearch).
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused(focused)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(tr("Effacer"))
                .accessibilityLabel(tr("Effacer"))
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary.opacity(0.6)))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(focused.wrappedValue ? 0.7 : 0), lineWidth: 2)
        )
    }
}

/// Menu contextuel commun aux listes de paquets.
struct PackageMenu: View {
    @ObservedObject private var model = AppModel.shared
    let ids: Set<String>
    @Binding var pending: PendingAction?
    let onUpgrade: (BrewPackage) -> Void

    var body: some View {
        let selected = model.packages.filter { ids.contains($0.id) }
        if selected.count == 1, let p = selected.first {
            if p.outdated {
                Button(model.waits[p.id] == nil ? tr("Mettre à jour %@", p.title) : tr("Mettre à jour %@ maintenant", p.title)) {
                    onUpgrade(p)
                }
                .disabled(p.pinned)
            }
            if p.outdated || model.isIgnored(p) {
                Button(model.isIgnored(p) ? tr("Ne plus ignorer les mises à jour") : tr("Ignorer les mises à jour")) {
                    model.setIgnored(p, !model.isIgnored(p))
                }
            }
            Divider()
            if let home = p.homepage, let url = URL(string: home) {
                Button(tr("Ouvrir la page du projet")) { NSWorkspace.shared.open(url) }
            }
            if let app = p.appPaths.first {
                Button(tr("Afficher dans le Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app)])
                }
            }
            Button(tr("Copier la commande brew upgrade")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("brew upgrade \(p.kind.flag) \(p.name)", forType: .string)
            }
            Divider()
            Button(tr("Désinstaller %@…", p.title), role: .destructive) {
                pending = PendingAction(kind: .uninstall(p))
            }
        } else if selected.count > 1 {
            let upgradable = selected.filter { $0.outdated && !$0.pinned }
            Button(tr("Mettre à jour %d paquets", upgradable.count)) {
                pending = .upgradeOrConfirm(.ids(Set(upgradable.map(\.id))))
            }
            .disabled(upgradable.isEmpty)
            Button(tr("Ignorer les mises à jour")) {
                for p in selected { model.setIgnored(p, true) }
            }
            Button(tr("Ne plus ignorer les mises à jour")) {
                for p in selected { model.setIgnored(p, false) }
            }
        }
    }
}

struct PackageConfirmations: ViewModifier {
    @ObservedObject private var model = AppModel.shared
    @Binding var pending: PendingAction?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                presenting: pending) { action in
                switch action.kind {
                case .upgrade(let confirmation):
                    // Le choix sûr en premier : c'est lui que Retour déclenche. Sans choix sûr, Retour ne fait rien
                    // (rôle destructif : macOS ne lui donne pas Retour) ; Échap annule toujours.
                    if let safe = confirmation.safeLabel {
                        Button(safe) { model.upgrade(confirmation.safeSelection) }
                            .keyboardShortcut(.defaultAction)
                    }
                    Button(confirmation.confirmLabel, role: .destructive) { confirmation.confirm() }
                    Button(tr("Annuler"), role: .cancel) {}
                case .uninstall(let package):
                    Button(tr("Désinstaller"), role: .destructive) { model.uninstall(package) }
                    if package.kind == .cask {
                        Button(tr("Désinstaller et effacer ses données (--zap)"), role: .destructive) {
                            model.uninstall(package, zap: true)
                        }
                        if PermissionStore.hasFullDiskAccess() == false {
                            Button(Permission.fullDiskAccess.openLabel) { Permission.fullDiskAccess.openSettings() }
                        }
                    }
                    Button(tr("Annuler"), role: .cancel) {}
                }
            } message: { action in
                switch action.kind {
                case .upgrade(let confirmation):
                    Text(confirmation.message)
                case .uninstall(let package):
                    // Sans l'accès complet au disque, un --zap peut s'arrêter en route (dossier protégé par macOS).
                    if package.kind == .cask && PermissionStore.hasFullDiskAccess() == false {
                        Text("brew uninstall \(package.kind.flag) \(package.name)\n\n"
                             + tr("Pour effacer toutes ses données, Brasseur a parfois besoin de l'accès complet au disque, qu'il n'a pas."))
                    } else {
                        Text("brew uninstall \(package.kind.flag) \(package.name)")
                    }
                }
            }
    }

    private var title: String {
        guard let pending else { return "" }
        switch pending.kind {
        case .upgrade(let confirmation): return confirmation.title
        case .uninstall(let package): return tr("Désinstaller %@ ?", package.title)
        }
    }
}
