import SwiftUI

enum SidebarItem: String, Hashable, CaseIterable {
    case updates, installed, services, handover, search, log, whatsNew, settings

    var title: String {
        switch self {
        case .updates: return tr("Mises à jour")
        case .installed: return tr("Installés")
        case .services: return tr("Services")
        case .handover: return tr("À confier")
        case .search: return tr("Rechercher")
        case .log: return tr("Journal")
        case .whatsNew: return tr("Nouveautés")
        case .settings: return tr("Réglages")
        }
    }

    var systemImage: String {
        switch self {
        case .updates: return "arrow.down.circle"
        case .installed: return "shippingbox"
        case .services: return "gearshape.2"
        case .handover: return "tray.and.arrow.down"
        case .search: return "magnifyingglass"
        case .log: return "text.alignleft"
        case .whatsNew: return "sparkles"
        case .settings: return "gearshape"
        }
    }

    /// ⌘1 à ⌘4, dans l'ordre de la barre latérale. « Services » et « À confier » n'en ont pas : elles
    /// n'apparaissent que sur certains Mac, et les autres gardent toujours le même. Les réglages ont ⌘, dans le menu de l'app.
    var shortcut: KeyboardShortcut? {
        switch self {
        case .updates: return KeyboardShortcut("1")
        case .installed: return KeyboardShortcut("2")
        case .services, .handover, .whatsNew, .settings: return nil
        case .search: return KeyboardShortcut("3")
        case .log: return KeyboardShortcut("4")
        }
    }

    /// Sections qui ont un champ de recherche (⌘F) et un inspecteur.
    var isSearchable: Bool { self == .installed || self == .search }
    var hasInspector: Bool { self == .updates || self == .services || isSearchable }

    /// Sections affichées en haut de la barre latérale ; les nouveautés et les réglages sont posés en bas (`bottom`).
    /// « Services » n'apparaît que si une formule installée en fournit un, « À confier » que s'il y a des apps
    /// à proposer ; elles restent tant qu'on les regarde.
    @MainActor static var visible: [SidebarItem] {
        allCases.filter {
            switch $0 {
            case .whatsNew, .settings: return false
            case .services: return WindowState.shared.section == .services || WindowState.shared.hasServices
            case .handover: return WindowState.shared.section == .handover || WindowState.shared.hasHandover
            default: return true
            }
        }
    }

    static let bottom: [SidebarItem] = [.whatsNew, .settings]
}

/// État de la fenêtre principale partagé avec les menus : section affichée, inspecteur, demande de focus (⌘F).
/// Une seule fenêtre principale, d'où un singleton.
@MainActor
final class WindowState: ObservableObject {
    static let shared = WindowState()
    private let defaults = UserDefaults.standard

    @Published var section: SidebarItem {
        didSet {
            defaults.set(section.rawValue, forKey: "section")
            collapsed = false
        }
    }
    /// Onglet des réglages, gardé tant que l'app tourne.
    @Published var settingsTab = SettingsTab.updates
    /// Choix de l'utilisateur : afficher l'inspecteur quand une ligne est choisie.
    @Published var showInspector: Bool {
        didSet { defaults.set(showInspector, forKey: "showInspector") }
    }
    /// Il y a des apps à confier à Homebrew (tenu à jour par AppModel).
    @Published var hasHandover = false
    /// Une formule installée fournit un service (tenu à jour par ServicesModel).
    @Published var hasServices = false
    /// La section affichée a exactement une ligne choisie, donc quelque chose à montrer dans l'inspecteur.
    @Published var hasInspectedItem = false
    /// Inspecteur replié par macOS faute de place (ou refermé en tirant son bord) : ce n'est pas un choix
    /// enregistré. Il revient à la prochaine ligne choisie, au changement de section, ou par ⌃⌘I.
    @Published private var collapsed = false
    /// Incrémenté par ⌘F : la section affichée met le focus dans son champ de recherche.
    @Published private(set) var searchFocusRequest = 0

    private init() {
        let last = SidebarItem(rawValue: defaults.string(forKey: "section") ?? "") ?? .updates
        // Rien à confier, peut-être, cette fois-ci ; et on ne relance pas l'app pour revoir ses réglages ou les nouveautés.
        section = [.handover, .whatsNew, .settings].contains(last) ? .updates : last
        showInspector = defaults.object(forKey: "showInspector") as? Bool ?? true
    }

    var inspectorVisible: Bool { section.hasInspector && showInspector && hasInspectedItem && !collapsed }

    func toggleInspector() {
        if inspectorVisible {
            showInspector = false
        } else {
            revealInspector()
        }
    }

    /// Double-clic ou Retour sur une ligne, ou ⌃⌘I : la personne veut voir l'inspecteur.
    func revealInspector() {
        showInspector = true
        collapsed = false
    }

    /// Autre ligne choisie : un repli fait par macOS ne vaut que pour la ligne d'avant.
    func selectionChanged() { collapsed = false }

    func focusSearch() {
        guard section.isSearchable else { return }
        searchFocusRequest += 1
    }

    /// Présentation de l'inspecteur d'une section : visible seulement avec une ligne choisie.
    /// macOS referme l'inspecteur par ce lien quand la fenêtre manque de place : ce repli ne touche pas
    /// au choix enregistré (showInspector), que seuls le bouton de la barre d'outils et ⌃⌘I changent.
    func inspectorBinding(hasItem: Bool) -> Binding<Bool> {
        Binding(get: { self.showInspector && hasItem && !self.collapsed },
                set: { shown in
                    if shown { self.revealInspector() } else if self.showInspector && hasItem { self.collapsed = true }
                })
    }
}

struct MainView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var ui = WindowState.shared
    @ObservedObject private var transfer = AppListTransfer.shared
    @ObservedObject private var services = ServicesModel.shared
    /// Un fichier est glissé au-dessus de la fenêtre.
    @State private var dropTargeted = false
    /// Hauteur des lignes du bas de la barre latérale, mesurée : elle suit la taille des icônes choisie dans macOS.
    @State private var bottomHeight: CGFloat = 64
    private var section: Binding<SidebarItem?> {
        Binding(get: { ui.section }, set: { ui.section = $0 ?? .updates })
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: section) {
                ForEach(SidebarItem.visible, id: \.self, content: row)
            }
            // Nouveautés et Réglages, collés en bas : une seconde liste, pour garder l'apparence et la sélection
            // des lignes de macOS, avec la même section choisie que la première.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                List(selection: section) {
                    ForEach(SidebarItem.bottom, id: \.self, content: row)
                }
                .scrollDisabled(true)
                .scrollContentBackground(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) {
                    $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom
                } action: { _, height in
                    if height > 0 { bottomHeight = height }
                }
                .frame(height: bottomHeight)
            }
            // Dans cet ordre : posé après la largeur, le retrait du bouton la faisait oublier,
            // et la barre latérale s'ouvrait à 140 points (« Mises à jo… » coupé).
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if let error = model.lastOperationError {
                    Banner(text: error.text, style: .error,
                           fix: error.fix.map { permission in (permission.openLabel, { permission.openSettings() }) },
                           onOpen: ui.section == .log ? nil : { ui.section = .log },
                           onClose: { model.lastOperationError = nil })
                }
                if let error = model.loadError {
                    Banner(text: error, style: .error,
                           onOpen: ui.section == .log ? nil : { ui.section = .log },
                           onClose: nil)
                }
                Group {
                    switch ui.section {
                    case .updates: UpdatesView()
                    case .installed: InstalledView()
                    case .services: ServicesView()
                    case .handover: HandoverView()
                    case .search: SearchView()
                    case .log: LogView()
                    case .whatsNew: WhatsNewView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                StatusBar(showLog: { ui.section = .log })
            }
            // Un Brewfile ou une liste exportée, glissé sur la fenêtre : la même feuille que Fichier › Importer.
            .dropDestination(for: URL.self) { urls, _ in importDropped(urls) } isTargeted: { dropTargeted = $0 }
            .overlay { if dropTargeted { DropHint() } }
        }
        .toolbar {
            // Les mêmes boutons dans toutes les sections : rien ne se décale quand on change de section.
            ToolbarItemGroup {
                Button {
                    model.checkForUpdates()
                } label: {
                    Label(tr("Rechercher les mises à jour"), systemImage: "arrow.clockwise")
                }
                .help(tr("Cherche les nouvelles versions avec brew update (⌘R)"))
                .disabled(!model.isOnline)
                Button {
                    ui.toggleInspector()
                } label: {
                    Label(ui.inspectorVisible ? tr("Masquer l'inspecteur") : tr("Afficher l'inspecteur"),
                          systemImage: "sidebar.trailing")
                }
                .help(tr("Affiche ou masque les détails de la ligne choisie (⌃⌘I)"))
                .disabled(!ui.section.hasInspector)
            }
        }
        .sheet(item: $transfer.current) { AppListImportView(url: $0.url) }
    }

    private func importDropped(_ urls: [URL]) -> Bool {
        guard model.runner != nil, transfer.current == nil, urls.count == 1, let url = urls.first, url.isFileURL,
              (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false else { return false }
        transfer.open(url)
        return true
    }

    private func row(_ item: SidebarItem) -> some View {
        Label(item.title, systemImage: item.systemImage)
            .badge(badge(item))
            .tag(item)
    }

    private func badge(_ item: SidebarItem) -> Int {
        switch item {
        case .updates: return model.pendingCount
        // Comme la liste par défaut : les apps et les formules installées à la main, sans les dépendances.
        case .installed: return model.packages.filter { !$0.isDependency }.count
        case .services: return services.runningCount
        case .handover: return model.handoverApps.count
        case .search, .log, .whatsNew, .settings: return 0
        }
    }
}

/// Pendant qu'on glisse un fichier sur la fenêtre : ce qui se passera si on le lâche.
private struct DropHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: 2)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.08)))
            .overlay {
                Label(tr("Déposez le fichier pour importer la liste d'apps"), systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
            }
            .padding(8)
            .allowsHitTesting(false)
    }
}

struct Banner: View {
    enum Style { case error, info }
    let text: String
    let style: Style
    /// Ce qui règle le problème, quand Brasseur le sait.
    var fix: (label: String, action: () -> Void)?
    /// Ouvre le journal (clic sur le bandeau ou sur « Voir le journal »).
    var onOpen: (() -> Void)?
    let onClose: (() -> Void)?

    /// Erreur = orange (la couleur des problèmes), information = bleu (ce que fait Brasseur).
    private var tone: StatusTone { style == .error ? .problem : .activity }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: style == .error ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .foregroundStyle(tone.ink)
                .accessibilityLabel(style == .error ? tr("Erreur") : tr("Information"))
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
                // Sur le texte seulement : posée sur tout le bandeau, l'aide passait aussi aux boutons
                // (VoiceOver annonçait « Cliquez pour ouvrir le journal » sur « Fermer »).
                .help(onOpen == nil ? "" : tr("Cliquez pour ouvrir le journal"))
            if let fix { Button(fix.label, action: fix.action).controlSize(.small) }
            if let onOpen {
                Button(tr("Voir le journal"), action: onOpen).buttonStyle(.link)
            }
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help(tr("Fermer"))
                    .accessibilityLabel(tr("Fermer"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tone.fill(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tone.fill(0.25)))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        // Raccourci à la souris seulement : au clavier et avec VoiceOver, c'est le bouton « Voir le journal ».
        .onTapGesture { onOpen?() }
        .accessibilityElement(children: .contain)
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
    }
}

/// Date relative dans la langue de l'app (« il y a 2 minutes » / « 2 minutes ago »).
func relativeDate(_ date: Date) -> String {
    date.formatted(Date.RelativeFormatStyle(presentation: .named).locale(L10n.locale))
}

/// Jour et heure dans la langue de l'app (« vendredi 18 décembre à 14:20 »).
func exactDate(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute().locale(L10n.locale))
}

extension ReleaseWait {
    /// Info-bulle : depuis quand et jusqu'à quand l'app attend.
    var help: String {
        let until = tr("Attend jusqu'au %@.", exactDate(end))
        return released.map { tr("Version sortie le %@.", exactDate($0)) + "\n" + until } ?? until
    }
}

struct StatusBar: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var meter = DownloadMeter.shared
    let showLog: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let task = model.currentTask {
                ProgressView().controlSize(.small)
                Button(task, action: showLog).buttonStyle(.link).lineLimit(1)
                if let download = meter.state {
                    if let fraction = download.fraction {
                        ProgressView(value: fraction).progressViewStyle(.linear).controlSize(.small).frame(width: 90)
                            .accessibilityLabel(tr("Téléchargement"))
                    }
                    Text(download.text).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        .help(tr("Téléchargement"))
                }
                if !model.pendingTasks.isEmpty {
                    Text(trn(model.pendingTasks.count, "%d autre opération en attente", "%d autres opérations en attente"))
                        .foregroundStyle(.secondary)
                }
                Button(tr("Arrêter")) { model.cancelAll() }.controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(tr("Prêt")).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.isOnline {
                ProblemLabel(text: tr("Hors ligne"), symbol: "wifi.slash")
            } else if let error = model.lastCheckError {
                // La cause se lit directement (coupée si elle est longue, en entier dans l'info-bulle) ;
                // un clic ouvre le journal, qui garde la sortie complète de brew update.
                Button(action: showLog) {
                    ProblemLabel(text: tr("La vérification a échoué : %@", error), symbol: "exclamationmark.triangle.fill")
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(.link)
                .frame(maxWidth: 380, alignment: .trailing)
                .help(error + "\n" + tr("Cliquez pour ouvrir le journal"))
            } else if let tools = model.appleTools {
                // Rien n'est cassé : une simple invitation, sans la couleur d'un problème.
                Button { tools.openUpdate() } label: {
                    Label(tools.actionLabel, systemImage: "wrench.and.screwdriver").lineLimit(1)
                }
                .buttonStyle(.link)
                .help(AppleTools.help)
            }
            if let date = model.lastCheck {
                Text(tr("Dernière vérification : %@", relativeDate(date))).foregroundStyle(.secondary)
            } else {
                Text(tr("Pas encore vérifié")).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}

/// Problème signalé en une ligne : symbole orange (lisible dans les deux thèmes), texte en couleur primaire.
/// Colorer tout le texte en orange système ne donnait que 2,2:1 sur fond clair.
struct ProblemLabel: View {
    let text: String
    let symbol: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(StatusTone.problem.ink).accessibilityHidden(true)
        }
    }
}

/// Petites pastilles d'état d'un paquet. La couleur suit le sens (voir StatusTone) ;
/// le texte reste en couleur primaire et un symbole double la couleur.
/// Dans une table, quand la colonne est trop étroite, les pastilles ne gardent que leur symbole
/// (le mot reste dans l'info-bulle) ; dans l'inspecteur, elles passent à la ligne.
struct StatusBadges: View {
    @ObservedObject private var model = AppModel.shared
    let package: BrewPackage
    var wraps = false

    var body: some View {
        let chips = Self.chips(for: package)
        if wraps {
            FlowLayout(spacing: 4) {
                ForEach(chips.indices, id: \.self) { chips[$0] }
            }
        } else {
            ChipCell(chips: chips)
        }
    }

    @MainActor static func chips(for package: BrewPackage) -> [Chip] {
        let model = AppModel.shared
        var chips: [Chip] = []
        if model.activeIDs.contains(package.id) {
            chips.append(Chip(text: tr("en cours"), symbol: "arrow.down.circle.fill", tone: .activity, help: tr("Mise à jour en cours")))
        } else if model.queuedIDs.contains(package.id) {
            chips.append(Chip(text: tr("en attente"), symbol: "clock.fill", tone: .activity, help: tr("Attend son tour pour être mis à jour")))
        }
        // Rien à faire : une information, pas une alerte.
        if let wait = model.waits[package.id], !model.isActiveOrQueued(package.id) {
            chips.append(Chip(text: wait.remaining, symbol: "hourglass", tone: .neutral, help: wait.help))
        }
        if let cause = model.heldPackages[package.id], !model.isActiveOrQueued(package.id) {
            chips.append(Chip(text: tr("attend %@", cause.title), symbol: "hourglass", tone: .neutral, help: AppModel.heldHelp(cause)))
        }
        if package.inUse { chips.append(.inUse(help: package.usageDescription)) }
        if package.extensionActive {
            chips.append(Chip(text: tr("extension"), symbol: "puzzlepiece.extension.fill", tone: .running,
                              help: tr("Extension lancée par macOS (widget…) : %@. Elle ne bloque pas la mise à jour.",
                                       package.runningExtensions.joined(separator: ", "))))
        }
        if package.serviceRunning { chips.append(Chip(text: tr("service"), symbol: "gearshape.fill", tone: .running, help: tr("Service démarré avec brew services"))) }
        if package.needsAdmin { chips.append(Chip.admin) }
        if package.pinned { chips.append(Chip(text: tr("épinglé"), symbol: "pin.fill", tone: .neutral, help: tr("Épinglé avec brew pin : il garde sa version actuelle"))) }
        if model.isIgnored(package) { chips.append(Chip(text: tr("ignoré"), symbol: "eye.slash.fill", tone: .neutral, help: tr("Ses mises à jour sont ignorées par « Tout mettre à jour » et par la mise à jour automatique"))) }
        if package.isDependency { chips.append(Chip(text: tr("dépendance"), symbol: "link", tone: .neutral, help: tr("Installé parce qu'un autre paquet en a besoin"))) }
        if package.deprecated { chips.append(Chip(text: tr("obsolète"), symbol: "exclamationmark.triangle.fill", tone: .problem, help: tr("Obsolète ou désactivé dans Homebrew"))) }
        return chips
    }
}

/// Les pastilles d'une cellule de table. Colonne trop étroite : seule la première garde son mot (le temps
/// restant d'une app en attente), puis plus aucune.
struct ChipCell: View {
    let chips: [Chip]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { ForEach(chips.indices, id: \.self) { chips[$0] } }
            HStack(spacing: 3) { ForEach(chips.indices, id: \.self) { $0 == 0 ? chips[$0] : chips[$0].compact } }
            HStack(spacing: 3) { ForEach(chips.indices, id: \.self) { chips[$0].compact } }
        }
        // Une cellule de table = une phrase pour VoiceOver (« utilisé, admin »), en mode compact aussi.
        .accessibilityElement(children: .combine)
    }
}

/// Dispose ses éléments en ligne et passe à la ligne suivante quand la largeur manque.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

/// Pastille compacte : fond teinté de la couleur du sens, symbole coloré, texte en couleur primaire.
/// Le texte ne dépend plus de la couleur : de 8,4:1 à 13,6:1 sur le fond teinté, en clair comme en sombre,
/// contre 1,8:1 à 3,4:1 en clair quand le texte prenait la couleur système ; le symbole dépasse 3,6:1.
struct Chip: View {
    let text: String
    let symbol: String
    let tone: StatusTone
    var help: String = ""
    /// Symbole seul, pour une colonne étroite : le mot passe dans l'info-bulle et dans le libellé VoiceOver.
    var isCompact = false
    /// Ligne sélectionnée d'une Table ou d'une List : le fond d'accent remplace nos teintes.
    @Environment(\.backgroundProminence) private var prominence

    /// « admin » est une information (le mot de passe sera demandé), pas une erreur.
    static var admin: Chip {
        Chip(text: tr("admin"), symbol: "lock.fill", tone: .neutral,
             help: tr("Demande le mot de passe administrateur : Brasseur ne le met à jour tout seul que dans les 15 minutes qui suivent sa saisie"))
    }

    static func inUse(help: String) -> Chip {
        Chip(text: tr("utilisé"), symbol: "play.circle.fill", tone: .running, help: help)
    }

    var compact: Chip {
        var chip = self
        chip.isCompact = true
        return chip
    }

    var body: some View {
        let selected = prominence == .increased
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(tone.ink))
                .accessibilityHidden(true)
            if !isCompact { Text(text) }
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, isCompact ? 4 : 6).padding(.vertical, 1)
        .background(Capsule().fill(selected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(tone.fill())))
        // Jamais de mot coupé (« ut… ») : faute de place, StatusBadges passe aux symboles seuls.
        .fixedSize()
        // .ignore et non .combine : sans texte visible, il n'y a rien à regrouper et VoiceOver sautait la pastille.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
        .help(isCompact ? (help.isEmpty ? text : text + "\n" + help) : help)
    }
}
