import AppKit
import SwiftUI

struct SearchView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var ui = WindowState.shared
    @State private var query = ""
    @FocusState private var queryFocused: Bool
    @State private var results: [SearchResult] = []
    @State private var searching = false
    @State private var error: String?
    @State private var selection: String?
    @State private var details: PackageDetails?
    /// Le résultat auquel `details` correspond : jamais les détails du résultat précédent sous un autre nom.
    @State private var detailsID: String?
    @State private var summaries: [String: CaskSummary] = [:]
    /// Paquets à découvrir quand la recherche est vide (statistiques de Homebrew).
    @State private var trends: HomebrewTrends?
    @State private var trendsFilter: UpdatesView.Filter = .all

    /// Moins de deux caractères : pas de recherche, on montre les paquets à découvrir.
    private var browsing: Bool { query.trimmingCharacters(in: .whitespaces).count < 2 }
    private var popular: [TrendRow] { discover(trends?.popular ?? []) }
    /// Sans ceux déjà montrés dans « Les plus installées ».
    private var rising: [TrendRow] { discover(trends?.rising ?? [], excluding: Set(popular.map(\.id))) }
    /// Les lignes à l'écran : un résultat choisi qui n'y est plus ne reste pas dans l'inspecteur.
    private var shown: [SearchResult] { browsing ? (popular + rising).map(\.result) : results }

    var body: some View {
        let selected = shown.first { $0.id == selection }
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(tr("Chercher une app ou une formule"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($queryFocused)
                    .onExitCommand { query = "" }
                if searching { ProgressView().controlSize(.small) }
            }
            .padding(12)
            Divider()
            Group {
                if let error {
                    EmptyState(title: tr("Recherche impossible"), systemImage: "exclamationmark.triangle",
                               message: error)
                } else if browsing {
                    if trends != nil, !popular.isEmpty || !rising.isEmpty || trendsFilter != .all {
                        trendsList
                    } else {
                        EmptyState(title: tr("Rechercher dans Homebrew"), systemImage: "magnifyingglass",
                                   message: tr("Tapez au moins deux caractères : Brasseur cherche dans les noms et les descriptions."))
                    }
                } else if results.isEmpty && !searching {
                    EmptyState(title: tr("Aucun résultat pour « %@ »", query), systemImage: "magnifyingglass",
                               message: tr("Vérifiez l'orthographe ou essayez un autre mot."))
                } else {
                    List(results, selection: $selection) { row($0) }
                        .modifier(ResultMenu(items: results, summaries: summaries, details: details, detailsID: detailsID))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Même inspecteur que Mises à jour et Installés : à droite, ouvert quand un résultat est choisi.
        .inspector(isPresented: ui.inspectorBinding(hasItem: selected != nil)) {
            Group {
                if let selected {
                    DetailPane(result: selected, details: detailsID == selected.id ? details : nil,
                               loading: detailsID != selected.id, summary: summaries[selected.id])
                }
            }
            .brasseurInspectorWidth()
        }
        .onChange(of: selected != nil, initial: true) { _, has in ui.hasInspectedItem = has }
        .onChange(of: selection) { ui.selectionChanged() }
        .onChange(of: ui.searchFocusRequest) { queryFocused = true }
        #if TOURNAGE
        .onReceive(NotificationCenter.default.publisher(for: Tournage.choisirResultat)) { _ in selection = results.first?.id }
        #endif
        .onAppear {
            // Arrivée dans la section : on peut taper tout de suite. Au tour suivant, pour passer
            // après la barre latérale, qui garde sinon le focus du clic.
            DispatchQueue.main.async { queryFocused = true }
        }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { results = []; error = nil; searching = false; return }
            searching = true   // pendant la courte attente aussi : pas de « Aucun résultat » prématuré
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let r = await model.search(q)
            guard !Task.isCancelled else { return }
            searching = false
            switch r {
            case .success(let list): results = rank(list, for: q); error = nil
            case .failure(let e): results = []; error = e.localizedDescription
            }
            // Site (pour l'icône), description et besoin du mot de passe des premiers résultats :
            // un appel pour les apps, un pour les formules.
            let missing = results.filter { summaries[$0.id] == nil }.prefix(60)
            async let casks = model.summaries(.cask, missing.filter { $0.kind == .cask }.map(\.name))
            async let formulae = model.summaries(.formula, missing.filter { $0.kind == .formula }.map(\.name))
            let found = await casks.merging(await formulae) { $1 }
            guard !Task.isCancelled else { return }
            summaries.merge(found) { $1 }
        }
        .task { await loadTrends() }
        .task(id: selection) {
            guard let result = shown.first(where: { $0.id == selection }), detailsID != result.id else { return }
            let d = await model.details(result.kind, result.name)
            guard !Task.isCancelled else { return }
            details = d
            detailsID = result.id
        }
    }

    /// Les deux listes côte à côte, pour les voir d'un coup d'œil ; l'une sous l'autre quand la place manque
    /// (inspecteur ouvert, fenêtre étroite).
    private var trendsList: some View {
        let popular = popular, rising = rising
        let menu = ResultMenu(items: (popular + rising).map(\.result), summaries: summaries,
                              details: details, detailsID: detailsID)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("", selection: $trendsFilter) {
                    ForEach(UpdatesView.Filter.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 8)
                Text(tr("D'après les statistiques publiques de Homebrew"))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            GeometryReader { geo in
                Group {
                    if geo.size.width >= 720 {
                        HStack(spacing: 0) {
                            List(selection: $selection) { trendSection(.popular, popular) }.modifier(menu)
                            Divider()
                            List(selection: $selection) { trendSection(.rising, rising) }.modifier(menu)
                        }
                    } else {
                        List(selection: $selection) {
                            trendSection(.popular, popular)
                            trendSection(.rising, rising)
                        }
                        .modifier(menu)
                    }
                }
                // Changer de filtre fait glisser les lignes au lieu de les remplacer d'un coup.
                .animation(.easeOut(duration: 0.2), value: trendsFilter)
            }
        }
    }

    @ViewBuilder private func trendSection(_ list: TrendList, _ rows: [TrendRow]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    TrendRowView(row: row, list: list, rank: index + 1, homepage: summaries[row.id]?.homepage)
                        .tag(row.id)
                }
            } header: {
                // La période sous le titre : les chiffres de la colonne valent pour les 30 derniers jours.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: list.symbol).foregroundStyle(ReadableColor.amber)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(list.title).foregroundStyle(.primary)
                        Text(list.period).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .font(.title3.weight(.semibold))
                .padding(.bottom, 4)
                .accessibilityElement(children: .combine)
                .help(list.help)
            }
        }
    }

    private func row(_ r: SearchResult) -> some View {
        SearchRow(result: r, installed: model.isInstalled(r.kind, r.name),
                  appPath: model.installedPackage(r.kind, r.name)?.appPaths.first,
                  homepage: summaries[r.id]?.homepage,
                  fallbackDesc: summaries[r.id]?.desc ?? "")
            .tag(r.id)
    }

    /// Les premiers paquets d'une liste qui ne sont pas sur le Mac, avec leur nom et leur description.
    /// Un paquet dont `brew info` n'a rien dit, ou qu'Homebrew a retiré, n'apparaît pas.
    private func discover(_ list: [TrendItem], excluding: Set<String> = []) -> [TrendRow] {
        Array(candidates(list).lazy
            .filter { !excluding.contains($0.id) }
            .compactMap { item -> TrendRow? in
                guard let s = summaries[item.id], !s.retired else { return nil }
                return TrendRow(result: SearchResult(kind: item.kind, name: item.name, displayName: s.displayName,
                                                     desc: s.desc),
                                trend: item)
            }
            .prefix(Self.trendsCount))
    }

    private static let trendsCount = 12

    /// Ceux d'une liste qui ne sont pas installés et qui ont le type choisi.
    private func candidates(_ list: [TrendItem]) -> [TrendItem] {
        list.filter { item in
            switch trendsFilter {
            case .apps where item.kind != .cask, .formulae where item.kind != .formula: return false
            default: return !model.isInstalled(item.kind, item.name)
            }
        }
    }

    /// Les listes, puis le nom et la description de leurs premiers paquets de chaque type :
    /// de quoi remplir les deux sections quel que soit le filtre, en deux appels à brew.
    private func loadTrends() async {
        guard trends == nil, let found = await model.trends() else { return }
        func firsts(_ kind: PackageKind) -> [String] {
            let lists = [found.popular, found.rising].map { list in
                list.filter { $0.kind == kind && !model.isInstalled(kind, $0.name) }.prefix(Self.trendsCount * 3)
            }
            return Array(Set(lists.joined().map(\.name)).subtracting(
                summaries.keys.compactMap { $0.hasPrefix(kind.rawValue + ":") ? String($0.dropFirst(kind.rawValue.count + 1)) : nil }))
        }
        let caskNames = firsts(.cask), formulaNames = firsts(.formula)
        async let casks = model.summaries(.cask, caskNames)
        async let formulae = model.summaries(.formula, formulaNames)
        let info = await casks.merging(await formulae) { $1 }
        guard !Task.isCancelled else { return }
        summaries.merge(info) { $1 }
        trends = found
    }

    /// Par pertinence (nom exact, puis nom qui commence par la recherche, puis nom qui la contient,
    /// puis description seule), et par ordre alphabétique dans chaque groupe.
    private func rank(_ list: [SearchResult], for q: String) -> [SearchResult] {
        let lower = q.lowercased()
        func score(_ r: SearchResult) -> Int {
            let n = r.name.lowercased(), d = r.displayName.lowercased()
            if n == lower || d == lower { return 0 }
            if n.hasPrefix(lower) || d.hasPrefix(lower) { return 1 }
            if n.contains(lower) || d.contains(lower) { return 2 }
            return 3
        }
        func title(_ r: SearchResult) -> String { r.displayName.isEmpty ? r.name : r.displayName }
        return list.sorted { a, b in
            let sa = score(a), sb = score(b)
            if sa != sb { return sa < sb }
            let order = title(a).localizedStandardCompare(title(b))
            return order != .orderedSame ? order == .orderedAscending : a.kind.rawValue < b.kind.rawValue
        }
    }
}

/// Un paquet des tendances : ce que montre la ligne, et ses chiffres.
struct TrendRow: Identifiable {
    let result: SearchResult
    let trend: TrendItem
    var id: String { result.id }
}

enum TrendList {
    case popular, rising

    var title: String { self == .popular ? tr("Les plus installées") : tr("En hausse") }
    var symbol: String { self == .popular ? "chart.bar.fill" : "chart.line.uptrend.xyaxis" }
    var period: String {
        self == .popular ? tr("Installations des 30 derniers jours")
                         : tr("30 derniers jours, comparés aux deux mois d'avant")
    }
    var help: String {
        self == .popular ? tr("Les plus installées ces 30 derniers jours, parmi celles qui ne sont pas sur ce Mac.")
                         : tr("Leur part des installations a le plus grandi ces 30 derniers jours, par rapport aux deux mois d'avant.")
    }
}

/// Ligne des tendances : rang, icône, nom et description, puis le chiffre qui la place dans sa liste
/// (installations du mois, ou hausse).
struct TrendRowView: View {
    let row: TrendRow
    let list: TrendList
    let rank: Int
    var homepage: String?
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let r = row.result
        let selected = prominence == .increased
        HStack(spacing: 10) {
            if list == .popular {
                // Le podium en ambre, le reste en retrait : le classement se lit d'un coup d'œil.
                Text(rank.formatted())
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(selected ? AnyShapeStyle(.primary)
                                     : rank <= 3 ? AnyShapeStyle(ReadableColor.amber) : AnyShapeStyle(.tertiary))
                    .frame(minWidth: 22, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            PackageIcon(kind: r.kind, appPath: nil, homepage: homepage, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(r.displayName.isEmpty ? r.name : r.displayName).fontWeight(.medium)
                        .lineLimit(1).layoutPriority(1)
                    if !r.displayName.isEmpty {
                        Text(r.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if !r.desc.isEmpty {
                    Text(r.desc).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            figure(selected: selected).fixedSize()
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder private func figure(selected: Bool) -> some View {
        switch list {
        case .popular:
            Text(row.trend.installs.formatted(.number.notation(.compactName).locale(L10n.locale)))
                .font(.callout).monospacedDigit()
                .foregroundStyle(.secondary)
                .help(installsText)
        case .rising:
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
                Text(riseText)
            }
            .font(.caption.weight(.semibold)).monospacedDigit()
            .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(ReadableColor.amber))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(selected ? AnyShapeStyle(.quaternary)
                                       : AnyShapeStyle(Color(nsColor: ReadableColor.beer).opacity(0.16))))
            .help(tr("Part des installations ces 30 derniers jours, comparée aux deux mois d'avant"))
        }
    }

    private var installsText: String {
        tr("%@ installations ces 30 derniers jours", row.trend.installs.formatted(.number.locale(L10n.locale)))
    }

    private var riseText: String {
        (row.trend.rise - 1).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())
            .locale(L10n.locale))
    }

    private var accessibilityText: String {
        let r = row.result
        let name = r.displayName.isEmpty ? r.name : r.displayName
        switch list {
        case .popular: return "\(rank). \(name), \(installsText). \(r.desc)"
        case .rising: return "\(name), \(tr("en hausse de %@", riseText)). \(r.desc)"
        }
    }
}

/// Menu contextuel et double-clic d'une liste de résultats.
private struct ResultMenu: ViewModifier {
    @ObservedObject private var ui = WindowState.shared
    let items: [SearchResult]
    let summaries: [String: CaskSummary]
    let details: PackageDetails?
    let detailsID: String?

    func body(content: Content) -> some View {
        content.contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let r = items.first(where: { $0.id == ids.first }) {
                SearchResultMenu(result: r, summary: summaries[r.id], details: detailsID == r.id ? details : nil)
            }
        } primaryAction: { ids in
            // Double-clic ou Retour : rouvrir l'inspecteur s'il a été masqué.
            if !ids.isEmpty { ui.revealInspector() }
        }
    }
}

struct SearchRow: View {
    let result: SearchResult
    let installed: Bool
    var appPath: String?
    var homepage: String?
    /// Description venue de `brew info` quand la recherche par nom n'en donne pas.
    var fallbackDesc = ""

    var body: some View {
        let desc = result.desc.isEmpty ? fallbackDesc : result.desc
        HStack(spacing: 8) {
            PackageIcon(kind: result.kind, appPath: appPath, homepage: homepage, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    // Sur une ligne : un nom très long se coupe (l'identifiant d'abord) au lieu de casser la ligne.
                    Text(result.displayName.isEmpty ? result.name : result.displayName).fontWeight(.medium)
                        .lineLimit(1).layoutPriority(1)
                    if !result.displayName.isEmpty {
                        Text(result.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if installed { Chip(text: tr("installé"), symbol: "checkmark.circle.fill", tone: .success) }
                }
                if !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Menu contextuel d'un résultat de recherche : les mêmes actions que son inspecteur.
struct SearchResultMenu: View {
    @ObservedObject private var model = AppModel.shared
    let result: SearchResult
    let summary: CaskSummary?
    let details: PackageDetails?

    var body: some View {
        let title = result.displayName.isEmpty ? result.name : result.displayName
        let label = AppModel.installLabel(result.name)
        let installing = model.currentTask == label || model.pendingTasks.contains(label)
        if !model.isInstalled(result.kind, result.name) {
            Button(tr("Installer %@", title)) {
                model.install(result.kind, result.name, needsAdmin: details?.needsAdmin ?? summary?.needsAdmin ?? false)
            }
            .disabled(installing || !model.isOnline || details?.disabled == true)
            Divider()
        }
        if let home = details?.homepage ?? summary?.homepage, let url = URL(string: home) {
            Button(tr("Ouvrir la page du projet")) { NSWorkspace.shared.open(url) }
        }
        Button(tr("Copier la commande brew install")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("brew install \(result.kind.flag) \(result.name)", forType: .string)
        }
    }
}

/// Inspecteur d'un résultat de recherche : même structure que celui d'un paquet installé
/// (en-tête, action, description, informations).
struct DetailPane: View {
    @ObservedObject private var model = AppModel.shared
    let result: SearchResult
    let details: PackageDetails?
    let loading: Bool
    var summary: CaskSummary?

    var body: some View {
        let installed = model.isInstalled(result.kind, result.name)
        let installing = model.currentTask == AppModel.installLabel(result.name) || model.pendingTasks.contains(AppModel.installLabel(result.name))
        let desc = details?.desc ?? (result.desc.isEmpty ? summary?.desc ?? "" : result.desc)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                InspectorHeader(kind: result.kind, name: result.name,
                                title: result.displayName.isEmpty ? result.name : result.displayName,
                                appPath: model.installedPackage(result.kind, result.name)?.appPaths.first,
                                homepage: details?.homepage ?? summary?.homepage)

                VStack(alignment: .leading, spacing: 8) {
                    if installed {
                        Label {
                            Text(tr("Installé"))
                        } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(StatusTone.success.ink)
                                .accessibilityHidden(true)
                        }
                    } else {
                        Button(installing ? tr("En attente…") : tr("Installer")) { model.install(result.kind, result.name, needsAdmin: details?.needsAdmin ?? summary?.needsAdmin ?? false) }
                            .buttonStyle(.borderedProminent)
                            .disabled(installing || !model.isOnline || details?.disabled == true)
                    }
                    if !model.isOnline {
                        ProblemLabel(text: tr("Hors ligne : installation impossible pour le moment."), symbol: "wifi.slash")
                    }
                }

                if !desc.isEmpty {
                    Text(desc).fixedSize(horizontal: false, vertical: true)
                }

                if loading {
                    ProgressView().controlSize(.small)
                } else if let d = details {
                    if let lifecycle = d.lifecycle { LifecycleNotice(lifecycle: lifecycle) }
                    InspectorSection {
                        if d.needsAdmin { Chip.admin }
                        InspectorField(tr("Version")) {
                            Text(d.version).monospacedDigit().textSelection(.enabled)
                        }
                        if let home = d.homepage, let url = URL(string: home) {
                            InspectorField(tr("Site")) { WebsiteLink(address: home, url: url) }
                        }
                        if !d.dependencies.isEmpty {
                            InspectorField(tr("Dépendances")) {
                                Text(d.dependencies.joined(separator: ", ")).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        InspectorField(tr("Commande")) {
                            Text("brew install \(result.kind.flag) \(result.name)").font(.body.monospaced())
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let caveats = d.caveats, !caveats.isEmpty {
                        InspectorSection {
                            InspectorField(tr("À savoir")) {
                                Text(caveats).font(.callout.monospaced()).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else {
                    Text(tr("Impossible de charger les détails : le Mac est peut-être hors ligne."))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// État vide qui se replie sur plusieurs lignes quand la place manque
/// (ContentUnavailableView garde son texte sur une ligne et élargit la fenêtre).
struct EmptyState: View {
    /// nil quand le titre de la section dit déjà l'essentiel.
    let title: String?
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            if let title {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(message)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        // Pas de fixedSize vertical : mesurée à largeur nulle (taille minimale de la fenêtre), la vue
        // réclamait la hauteur d'un texte coupé lettre par lettre et repoussait l'en-tête et la barre d'état.
        // Avec une vraie largeur, le texte passe à la ligne tout seul.
        .padding(20)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    }
}
