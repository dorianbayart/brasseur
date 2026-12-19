import AppKit
import SwiftUI

/// Section « À confier » : les apps installées sans Homebrew, qu'il pourrait mettre à jour.
struct HandoverView: View {
    @ObservedObject private var model = AppModel.shared
    @State private var selection = Set<String>()
    @State private var pending: HandoverConfirmation?

    var body: some View {
        let apps = model.handoverApps
        let ready = ready(apps)

        VStack(spacing: 0) {
            TitleAndActionsLayout {
                header(apps)
                HStack {
                    if ready.count > 1 {
                        Button(tr("Tout confier (%d)", ready.count)) { start(ready) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.isOnline)
                    }
                }
            }
            .padding(16)

            if apps.isEmpty {
                EmptyState(title: nil, systemImage: model.handoverAllIgnored ? "eye.slash" : "checkmark.seal",
                           message: model.handoverAllIgnored
                               ? tr("Vous ne voulez plus qu'on vous propose les apps restantes. Leur liste est dans les Réglages, onglet « Ignorés ».")
                               : tr("Homebrew gère déjà toutes les apps qu'il connaît sur ce Mac."))
            } else {
                Table(apps, selection: $selection) {
                    TableColumn(tr("Nom")) { app in NameCell(app: app) }
                        .width(min: 160, ideal: 260)
                    TableColumn(tr("Version")) { app in HandoverVersionCell(app: app) }
                        .width(min: 150, ideal: 180, max: 260)
                    TableColumn(tr("État")) { app in ChipCell(chips: chips(app)) }
                        .width(min: 40, ideal: 130, max: 220)
                    TableColumn("") { app in action(app) }
                        .width(min: 135, ideal: 140, max: 150)
                }
                .contextMenu(forSelectionType: String.self) { ids in menu(apps.filter { ids.contains($0.id) }) }
            }
        }
        .onAppear { model.refreshHandover() }
        .confirmationDialog(pending?.title ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            presenting: pending) { confirmation in
            // Le choix sûr en premier, comme pour les mises à jour : c'est lui que Retour déclenche.
            if !confirmation.others.isEmpty {
                Button(trn(confirmation.others.count, "Confier seulement l'autre app", "Confier seulement les %d autres apps")) {
                    model.handOver(confirmation.others)
                }
                .keyboardShortcut(.defaultAction)
            }
            Button(tr("Fermer, confier et relancer"), role: .destructive) {
                model.handOver(confirmation.requests, approvedToClose: Set(confirmation.closing.map(\.id)))
            }
            Button(tr("Annuler"), role: .cancel) {}
        } message: { confirmation in
            Text(UpgradeConfirmation.message(confirmation.closing.map { tr("%@ : l'app sera fermée puis relancée.", $0.title) }))
        }
    }

    private func header(_ apps: [HandoverApp]) -> some View {
        let count = apps.count
        return VStack(alignment: .leading, spacing: 2) {
            Text(count == 0 ? tr("Rien à confier à Homebrew")
                            : trn(count, "%d app à confier à Homebrew", "%d apps à confier à Homebrew"))
                .font(.title2.weight(.semibold))
            if count > 0 {
                Text(trn(count, "Vous l'avez installée vous-même. Une fois confiée, elle est mise à jour avec les autres.",
                         "Vous les avez installées vous-même. Une fois confiées, elles sont mises à jour avec les autres."))
                    .foregroundStyle(.secondary)
                if apps.contains(where: \.updatesNeedAdmin) {
                    Text(trn(count, "Ses mises à jour attendront votre mot de passe.", "Les mises à jour des apps « admin » attendront votre mot de passe."))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Celles qui peuvent partir tout de suite : libres, sans cask à choisir, et pas à fermer soi-même d'abord.
    private func ready(_ apps: [HandoverApp]) -> [HandoverRequest] {
        apps.filter { !model.isActiveOrQueued($0.id) && !mustBeClosed($0) }.compactMap(\.onlyRequest)
    }

    /// Ouverte et à remplacer, alors que Brasseur n'a pas le droit de fermer les apps.
    private func mustBeClosed(_ app: HandoverApp) -> Bool {
        app.isOpen && !model.quitAndRelaunch && app.requests.allSatisfy(\.replacesApp)
    }

    /// Demande l'accord avant de fermer une app ouverte, comme pour une mise à jour.
    private func start(_ requests: [HandoverRequest]) {
        model.refreshUsage()
        let open = Set(model.handoverApps.filter(\.isOpen).map(\.id))
        let mustClose = { (r: HandoverRequest) in r.replacesApp && open.contains(r.app.id) }
        let closing = requests.filter(mustClose)
        // Sans l'option, l'app vient d'être ouverte : handOver dit de la fermer, sans toucher aux autres.
        guard model.quitAndRelaunch, !closing.isEmpty else {
            model.handOver(requests)
            return
        }
        pending = HandoverConfirmation(requests: requests, closing: closing.map(\.app),
                                       others: requests.filter { !mustClose($0) })
    }

    @ViewBuilder private func action(_ app: HandoverApp) -> some View {
        if model.isActiveOrQueued(app.id) {
            QueueState(id: app.id)
        } else {
            HStack(spacing: 8) {
                mainAction(app)
                Spacer(minLength: 0)
                // Les mêmes choix qu'au clic droit, pour qui n'y pense pas.
                Menu { secondaryActions(app) } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden)
                    .fixedSize()
                    .help(tr("Autres actions"))
                    .accessibilityLabel(tr("Autres actions pour %@", app.title))
            }
        }
    }

    @ViewBuilder private func mainAction(_ app: HandoverApp) -> some View {
        if mustBeClosed(app) {
            Text(tr("À fermer d'abord")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                .help(tr("Fermez l'app pour pouvoir la confier, ou activez « Fermer puis relancer les apps ouvertes » dans les Réglages."))
        } else if let request = app.onlyRequest {
            Button(tr("Confier")) { start([request]) }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(!model.isOnline)
                .help(request.replacesApp ? tr("Homebrew installe sa version à la place de celle-ci. Vos données et vos réglages restent.")
                                          : tr("Homebrew prend cette app en charge, dans la version que vous avez."))
                .accessibilityLabel(tr("Confier %@ à Homebrew", app.title))
        } else {
            Menu(tr("Choisir…")) { choices(app) }
                .menuStyle(.button).buttonStyle(.bordered).controlSize(.small)
                .fixedSize()
                .disabled(!model.isOnline)
                .help(tr("Homebrew a plusieurs éditions de cette app : choisissez la vôtre."))
                .accessibilityLabel(tr("Choisir l'édition de %@", app.title))
        }
    }

    private func choices(_ app: HandoverApp) -> some View {
        ForEach(app.requests, id: \.cask.token) { request in
            Button("\(request.cask.token) (\(BrewPackage.shortVersion(request.cask.version)))") { start([request]) }
        }
    }

    private func chips(_ app: HandoverApp) -> [Chip] {
        var chips: [Chip] = []
        if app.isOpen { chips.append(.inUse(help: tr("L'app est ouverte en ce moment"))) }
        if app.updatesNeedAdmin {
            var admin = Chip.admin
            admin.help = tr("Une fois confiée, ses mises à jour demanderont le mot de passe administrateur : Brasseur ne la mettra à jour tout seul que dans les 15 minutes qui suivent sa saisie")
            chips.append(admin)
        }
        return chips
    }

    @ViewBuilder private func secondaryActions(_ app: HandoverApp) -> some View {
        if let home = app.casks.first?.homepage, let url = URL(string: home) {
            Button(tr("Ouvrir la page du projet")) { NSWorkspace.shared.open(url) }
        }
        Button(tr("Afficher dans le Finder")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
        }
        if !model.isActiveOrQueued(app.id) {
            Divider()
            Button(tr("Ne plus proposer")) { model.ignoreHandover(app) }
        }
    }

    @ViewBuilder private func menu(_ apps: [HandoverApp]) -> some View {
        let free = apps.filter { !model.isActiveOrQueued($0.id) }
        let ready = ready(apps)
        if apps.count == 1, let app = apps.first {
            if let request = ready.first {
                Button(tr("Confier %@ à Homebrew", app.title)) { start([request]) }.disabled(!model.isOnline)
            } else if !free.isEmpty, app.onlyRequest == nil {
                Menu(tr("Confier %@ à Homebrew", app.title)) { choices(app) }.disabled(!model.isOnline)
            }
            Divider()
            secondaryActions(app)
        } else if !free.isEmpty {
            if ready.count > 1 {
                Button(tr("Confier %d apps à Homebrew", ready.count)) { start(ready) }.disabled(!model.isOnline)
                Divider()
            }
            Button(tr("Ne plus proposer")) { free.forEach(model.ignoreHandover) }
        }
    }
}

/// Apps ouvertes à fermer pour les remplacer par la version de Homebrew.
private struct HandoverConfirmation {
    let requests: [HandoverRequest]
    let closing: [HandoverApp]
    let others: [HandoverRequest]

    var title: String {
        requests.count == 1 ? tr("Confier %@ à Homebrew ?", requests[0].app.title)
            : trn(closing.count, "Une des apps à confier est ouverte", "%d apps à confier sont ouvertes")
    }
}

/// « installée → celle de Homebrew » quand l'app sera remplacée, sinon la version installée.
private struct HandoverVersionCell: View {
    let app: HandoverApp

    var body: some View {
        let installed = app.version ?? "—"
        if let request = app.onlyRequest, request.replacesApp {
            VersionChange(installed: VersionText(short: installed, full: installed),
                          latest: VersionText(short: BrewPackage.shortVersion(request.cask.version), full: request.cask.version))
        } else {
            VersionText(short: installed, full: installed)
        }
    }
}
