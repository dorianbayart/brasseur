import AppKit
import SwiftUI

/// Largeurs de l'inspecteur, les mêmes dans toutes les sections.
extension View {
    func brasseurInspectorWidth() -> some View {
        inspectorColumnWidth(min: 250, ideal: 280, max: 440)
    }
}

/// Inspecteur à droite : tout ce qu'il faut savoir d'un paquet installé, et les actions.
/// Une colonne : en-tête (icône, nom), actions, description, informations, puis la désinstallation à part.
struct PackageInspector: View {
    @ObservedObject private var model = AppModel.shared
    let package: BrewPackage
    @Binding var pending: PendingAction?
    let onUpgrade: (BrewPackage) -> Void
    @State private var details: PackageDetails?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    InspectorHeader(kind: package.kind, name: package.name, title: package.title,
                                    appPath: package.appPaths.first, homepage: package.homepage)
                    if !StatusBadges.chips(for: package).isEmpty { StatusBadges(package: package, wraps: true) }
                }

                if package.outdated || model.isIgnored(package) {
                    VStack(alignment: .leading, spacing: 8) {
                        if package.outdated {
                            UpgradeButton(package: package, prominent: true) { onUpgrade(package) }
                        }
                        Button(model.isIgnored(package) ? tr("Ne plus ignorer les mises à jour")
                                                        : tr("Ignorer les mises à jour")) {
                            model.setIgnored(package, !model.isIgnored(package))
                        }
                    }
                }

                if !package.desc.isEmpty {
                    Text(package.desc).fixedSize(horizontal: false, vertical: true)
                }
                if let lifecycle = details?.lifecycle { LifecycleNotice(lifecycle: lifecycle) }

                InspectorSection {
                    InspectorField(tr("Version installée")) { selectable(package.installedVersion, monospaced: true) }
                    if package.outdated {
                        InspectorField(tr("Disponible")) { selectable(package.latestVersion, monospaced: true) }
                    }
                    if let wait = model.waits[package.id] {
                        if let released = wait.released {
                            InspectorField(tr("Sortie de cette version")) { selectable(exactDate(released)) }
                        }
                        InspectorField(tr("Fin de l'attente")) { selectable(exactDate(wait.end)) }
                    }
                    InspectorField(tr("Taille")) {
                        Text(package.size == nil ? tr("calcul en cours…") : package.formattedSize).monospacedDigit()
                    }
                    if let location {
                        InspectorField(tr("Emplacement")) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(location).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                                    .help(location)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: location)])
                                } label: { Image(systemName: "folder") }
                                .buttonStyle(.borderless)
                                .help(tr("Afficher dans le Finder"))
                                .accessibilityLabel(tr("Afficher dans le Finder"))
                            }
                        }
                    }
                    if let home = package.homepage, let url = URL(string: home) {
                        InspectorField(tr("Site")) { WebsiteLink(address: home, url: url) }
                    }
                    if package.inUse {
                        InspectorField(tr("Utilisé en ce moment")) { selectable(package.usageDescription) }
                    }
                    if package.extensionActive {
                        InspectorField(tr("Extension active")) {
                            selectable(package.runningExtensions.joined(separator: ", "))
                        }
                    }
                    let deps = details?.dependencies ?? []
                    if !deps.isEmpty {
                        InspectorField(tr("Dépendances")) { selectable(deps.joined(separator: ", ")) }
                    }
                    let users = model.dependents(of: package).map(\.name)
                    if !users.isEmpty {
                        InspectorField(tr("Utilisé par")) { usedBy(users) }
                    }
                }

                if let caveats = details?.caveats, !caveats.isEmpty {
                    InspectorSection {
                        InspectorField(tr("À savoir")) {
                            Text(caveats).font(.callout.monospaced()).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // Action destructive à part, en bas, loin des actions courantes.
                InspectorSection {
                    Button(tr("Désinstaller…"), role: .destructive) {
                        pending = PendingAction(kind: .uninstall(package))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: package.id) {
            details = nil
            let d = await model.details(package.kind, package.name)
            // Autre paquet choisi entre-temps : ses détails ne s'affichent pas sous ce nom.
            guard !Task.isCancelled else { return }
            details = d
        }
    }

    private var location: String? {
        if let app = package.appPaths.first { return app }
        guard let prefix = model.runner?.prefix else { return nil }
        let folder = package.kind == .formula ? "Cellar" : "Caskroom"
        return "\(prefix)/\(folder)/\(package.name)/\(package.installedVersion)"
    }

    /// Les paquets qui en ont besoin. Au-delà de 10 (xz en a des dizaines) : « et N autres »,
    /// avec la liste complète dans l'info-bulle.
    private func usedBy(_ names: [String]) -> some View {
        let shown = 10
        let text = names.count <= shown ? names.joined(separator: ", ")
            : names.prefix(shown).joined(separator: ", ") + " " + trn(names.count - shown, "et %d autre", "et %d autres")
        return selectable(text).help(names.joined(separator: ", "))
    }

    private func selectable(_ value: String, monospaced: Bool = false) -> some View {
        Text(value)
            .font(monospaced ? .body.monospacedDigit() : .body)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// En-tête commun aux inspecteurs (paquet installé, résultat de recherche) : icône, nom, puis « Type · identifiant ».
struct InspectorHeader: View {
    let kind: PackageKind
    let name: String
    let title: String
    var appPath: String?
    var homepage: String?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            PackageIcon(kind: kind, appPath: appPath, homepage: homepage, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(kind.label) · \(name)")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(kind.help)
            }
        }
    }
}

/// Adresse du site dans un inspecteur, sur une ligne, coupée au milieu si elle est longue (en entier dans l'info-bulle).
/// Le libellé est un Text à part : posés sur le Link, lineLimit et truncationMode étaient ignorés,
/// et une longue adresse passait sur deux lignes, la seconde centrée.
struct WebsiteLink: View {
    let address: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            Text(address).lineLimit(1).truncationMode(.middle)
        }
        .help(address)
    }
}

/// Groupe d'informations de l'inspecteur, séparé du reste par un filet.
struct InspectorSection<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            content
        }
    }
}

/// Une information : libellé discret au-dessus, valeur dessous. Dans une colonne étroite,
/// les valeurs longues (chemins, dépendances) gardent toute la largeur.
struct InspectorField<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            value
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
