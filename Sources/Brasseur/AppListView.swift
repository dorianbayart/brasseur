import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Exporter et importer la liste d'apps : les panneaux de fichier, puis la feuille de la fenêtre principale.
@MainActor
final class AppListTransfer: ObservableObject {
    static let shared = AppListTransfer()

    struct Import: Identifiable {
        let id = UUID()
        let url: URL
    }

    /// Liste ouverte, montrée dans la feuille.
    @Published var current: Import?

    func export() {
        let model = AppModel.shared
        let panel = NSSavePanel()
        panel.title = tr("Exporter la liste d'apps")
        panel.prompt = tr("Exporter")
        panel.nameFieldStringValue = "Brewfile"
        panel.canCreateDirectories = true
        // Un Brewfile n'a pas d'extension : macOS n'a pas à en ajouter une.
        panel.allowsOtherFileTypes = true
        let left = model.handoverApps.count
        panel.message = left == 0
            ? tr("Ouvrez ce fichier avec Brasseur sur un autre Mac pour y installer les mêmes apps.")
            : trn(left, "%d app installée sans Homebrew n'y sera pas. Pour l'ajouter, confiez-la d'abord à Homebrew.",
                  "%d apps installées sans Homebrew n'y seront pas. Pour les ajouter, confiez-les d'abord à Homebrew.")
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportAppList(to: url)
    }

    func open() {
        let panel = NSOpenPanel()
        panel.title = tr("Importer une liste d'apps")
        panel.message = tr("Choisissez une liste exportée par Brasseur, ou un Brewfile.")
        panel.prompt = tr("Ouvrir")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true   // « .Brewfile » est un nom courant
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    /// Fichier choisi dans le panneau, ou glissé sur la fenêtre.
    func open(_ url: URL) {
        AppDelegate.showMainWindow()
        current = Import(url: url)
    }
}

/// Les deux commandes, dans le menu Fichier et dans la section Installés.
/// Grisées seulement sans Homebrew : le menu Fichier ne suit pas tout de suite la fin de la lecture des paquets.
struct AppListCommands: View {
    var body: some View {
        Group {
            Button(tr("Exporter la liste d'apps…")) { AppListTransfer.shared.export() }
            Button(tr("Importer une liste d'apps…")) { AppListTransfer.shared.open() }
        }
        .disabled(AppModel.shared.runner == nil)
    }
}

/// Feuille d'import : ce qui manque sur ce Mac, à cocher. Rien ne s'installe avant le clic sur « Installer ».
struct AppListImportView: View {
    let url: URL
    @ObservedObject private var model = AppModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var comparison: AppListComparison?
    @State private var error: String?
    @State private var checked = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            header.padding(16)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer.padding(12)
        }
        .frame(width: 620, height: 520)
        .background(QuitWithSheet())
        .task { await load() }
    }

    private func load() async {
        do {
            let url = url
            let list = try await Task.detached { try AppList.read(url) }.value
            guard !list.entries.isEmpty else {
                error = tr("Ce fichier ne contient aucune app ni formule à installer.")
                return
            }
            // Ouverte dès le lancement : les paquets installés ne sont peut-être pas encore lus.
            while !model.loaded, model.loadError == nil { try await Task.sleep(for: .milliseconds(200)) }
            guard model.loaded, let found = await model.compare(list) else {
                if !Task.isCancelled { error = tr("Homebrew n'a pas répondu. Fermez cette fenêtre, puis réessayez.") }
                return
            }
            checked = found.suggested
            comparison = found
        } catch is CancellationError {
            // Feuille fermée pendant l'attente.
        } catch {
            self.error = tr("Ce fichier n'a pas pu être lu : ce n'est peut-être pas une liste d'apps.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.weight(.semibold))
            if let comparison {
                ForEach(notes(comparison), id: \.self) { Text($0).foregroundStyle(.secondary) }
            } else {
                Text(url.lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        guard let comparison else { return tr("Importer une liste d'apps") }
        let count = comparison.missing.count
        return count == 0 ? tr("Rien ne manque sur ce Mac")
            : trn(count, "%d paquet de la liste manque sur ce Mac", "%d paquets de la liste manquent sur ce Mac")
    }

    private func notes(_ c: AppListComparison) -> [String] {
        var notes: [String] = []
        if c.installed > 0 { notes.append(trn(c.installed, "%d autre est déjà installé.", "%d autres sont déjà installés.")) }
        if c.missing.contains(where: { $0.isThirdParty }) {
            notes.append(tr("Homebrew ne vérifie pas les dépôts tiers : cochez seulement ce que vous connaissez."))
        }
        if c.skipped > 0 {
            notes.append(trn(c.skipped, "%d ligne ignorée : Brasseur n'installe que les apps et les formules de Homebrew.",
                             "%d lignes ignorées : Brasseur n'installe que les apps et les formules de Homebrew."))
        }
        return notes
    }

    @ViewBuilder private var content: some View {
        if let error {
            EmptyState(title: tr("Import impossible"), systemImage: "exclamationmark.triangle", message: error)
        } else if let comparison {
            if comparison.missing.isEmpty {
                EmptyState(title: nil, systemImage: "checkmark.seal", message: tr("Ce Mac a déjà tout ce que contient la liste."))
            } else {
                List {
                    section(tr("Apps"), comparison.missing.filter { $0.entry.kind == .cask })
                    section(tr("Formules"), comparison.missing.filter { $0.entry.kind == .formula })
                }
            }
        } else {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(tr("Comparaison avec ce Mac…")).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ items: [AppListItem]) -> some View {
        if !items.isEmpty {
            Section(title) { ForEach(items) { row($0) } }
        }
    }

    private func row(_ item: AppListItem) -> some View {
        Toggle(isOn: Binding(get: { checked.contains(item.id) },
                             set: { on in if on { checked.insert(item.id) } else { checked.remove(item.id) } })) {
            HStack(spacing: 8) {
                NameCell(item: item)
                Spacer(minLength: 8)
                ChipCell(chips: chips(item)).fixedSize()
            }
        }
        .toggleStyle(.checkbox)
        .disabled(!item.canInstall)
    }

    private func chips(_ item: AppListItem) -> [Chip] {
        switch item.state {
        case .unknown:
            return [Chip(text: tr("introuvable"), symbol: "questionmark.circle.fill", tone: .problem,
                         help: tr("Homebrew ne connaît pas ce nom : le paquet a été retiré, ou vient d'un dépôt tiers"))]
        case .disabled:
            return [Chip(text: tr("désactivé"), symbol: "xmark.circle.fill", tone: .problem,
                         help: tr("Homebrew ne permet plus de l'installer"))]
        case .handover:
            return [Chip(text: tr("à confier"), symbol: "tray.and.arrow.down.fill", tone: .neutral,
                         help: tr("Cette app est déjà sur ce Mac, installée sans Homebrew : confiez-la depuis la section « À confier »"))]
        case .available:
            var chips: [Chip] = []
            if let tap = item.entry.tap {
                chips.append(Chip(text: tr("dépôt tiers"), symbol: "person.crop.circle.fill", tone: .neutral,
                                  help: tr("Vient de %@, que Homebrew ne vérifie pas", item.entry.tapURL ?? tap)))
            }
            if item.needsAdmin {
                var admin = Chip.admin
                admin.help = tr("Son installation demande le mot de passe administrateur")
                chips.append(admin)
            }
            return chips
        }
    }

    private var footer: some View {
        let items = comparison?.missing ?? []
        let suggested = comparison?.suggested ?? []
        let chosen = items.filter { checked.contains($0.id) }
        return HStack {
            if !checked.isEmpty {
                Button(tr("Tout décocher")) { checked = [] }
            } else if !suggested.isEmpty {
                Button(tr("Tout cocher")) { checked = suggested }
            }
            Spacer()
            if !model.isOnline { ProblemLabel(text: tr("Hors ligne"), symbol: "wifi.slash") }
            if !items.contains(where: \.canInstall) {
                Button(tr("Fermer")) { dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                Button(tr("Annuler"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Installer (%d)", chosen.count)) {
                    dismiss()
                    model.install(chosen)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty || !model.isOnline)
            }
        }
    }
}

/// Une feuille ouverte empêche l'app de se fermer : ⌘Q ne ferait rien, et Brasseur ne pourrait plus se mettre à jour.
/// `presentationPreventsAppTermination` fait la même chose, mais à partir de macOS 15.4 seulement.
private struct QuitWithSheet: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() { window?.preventsApplicationTerminationWhenModal = false }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

extension NameCell {
    init(item: AppListItem) {
        self.init(icon: PackageIcon(kind: item.entry.kind, homepage: item.homepage), title: item.title,
                  identifier: item.isThirdParty ? item.entry.fullName : item.title == item.entry.name ? nil : item.entry.name, desc: item.desc, help: item.desc)
    }
}
