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

    var body: some View {
        let selected = results.first { $0.id == selection }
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
                } else if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    EmptyState(title: tr("Rechercher dans Homebrew"), systemImage: "magnifyingglass",
                               message: tr("Tapez au moins deux caractères : Brasseur cherche dans les noms et les descriptions."))
                } else if results.isEmpty && !searching {
                    EmptyState(title: tr("Aucun résultat pour « %@ »", query), systemImage: "magnifyingglass",
                               message: tr("Vérifiez l'orthographe ou essayez un autre mot."))
                } else {
                    List(results, selection: $selection) { r in
                        SearchRow(result: r, installed: model.isInstalled(r.kind, r.name),
                                  appPath: model.installedPackage(r.kind, r.name)?.appPaths.first,
                                  homepage: summaries[r.id]?.homepage,
                                  fallbackDesc: summaries[r.id]?.desc ?? "")
                            .tag(r.id)
                    }
                    .contextMenu(forSelectionType: String.self) { ids in
                        if ids.count == 1, let r = results.first(where: { $0.id == ids.first }) {
                            SearchResultMenu(result: r, summary: summaries[r.id],
                                             details: detailsID == r.id ? details : nil)
                        }
                    } primaryAction: { ids in
                        // Double-clic ou Retour : rouvrir l'inspecteur s'il a été masqué.
                        if !ids.isEmpty { ui.revealInspector() }
                    }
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
        .task(id: selection) {
            guard let result = results.first(where: { $0.id == selection }), detailsID != result.id else { return }
            let d = await model.details(result.kind, result.name)
            guard !Task.isCancelled else { return }
            details = d
            detailsID = result.id
        }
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
