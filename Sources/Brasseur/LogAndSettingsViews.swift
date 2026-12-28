import AppKit
import SwiftUI

struct LogView: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("Journal des commandes brew")).font(.headline)
                Spacer()
                Button(tr("Diagnostiquer Homebrew (brew doctor)")) { model.doctor() }
                    .help(tr("Cherche les problèmes de votre installation de Homebrew et les liste dans ce journal"))
                    // En cours ou déjà dans la file : un second clic n'en ajouterait pas un autre.
                    .disabled(model.currentTask == AppModel.doctorLabel || model.pendingTasks.contains(AppModel.doctorLabel))
                // Lu au moment du clic : l'en-tête n'observe pas le journal.
                Button(tr("Copier")) {
                    let text = LogStore.shared.lines.map { "[\($0.date.formatted(date: .omitted, time: .standard))] \($0.text)" }
                        .joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Button(tr("Effacer")) { LogStore.shared.clear() }
            }
            .padding(12)
            Divider()
            LogLines()
        }
    }
}

/// Les lignes du journal : la seule vue qui suit LogStore, redessinée à chaque ligne écrite par brew.
private struct LogLines: View {
    @ObservedObject private var log = LogStore.shared
    @State private var scrollScheduled = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(log.lines) { line in
                        LogRow(line: line).id(line.id)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onAppear { if let last = log.lines.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            // Défilement vers la dernière ligne au plus dix fois par seconde : scrollTo à chaque ligne
            // coûtait l'essentiel du temps d'affichage quand brew écrit des centaines de lignes.
            .onChange(of: log.lines.last?.id) { _, id in
                guard id != nil, !scrollScheduled else { return }
                scrollScheduled = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    scrollScheduled = false
                    if let last = log.lines.last?.id { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
        }
    }
}

struct LogRow: View {
    let line: LogLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(line.date.formatted(date: .omitted, time: .standard))
                .foregroundStyle(.secondary)
            // Le genre de ligne se lit au symbole (colonne fixe pour garder le texte aligné),
            // le texte reste en couleur primaire ; seules les erreurs gardent leur couleur.
            Group {
                if let symbol {
                    Image(systemName: symbol.name).foregroundStyle(symbol.color).imageScale(.small)
                        .accessibilityLabel(symbol.spoken ?? "")
                        .accessibilityHidden(symbol.spoken == nil)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(width: 14)
            Text(line.text)
                .foregroundStyle(line.kind == .error ? StatusTone.problem.ink : Color.primary)
                .fontWeight(line.kind == .section ? .semibold : .regular)
                .textSelection(.enabled)
        }
        .font(.system(.callout, design: .monospaced))
        .padding(.top, line.kind == .section ? 8 : 0)
        // VoiceOver lit une ligne d'un trait : heure, genre (« Erreur »…), texte ;
        // les titres de commande sont des en-têtes, pour sauter d'une commande à l'autre.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(line.kind == .section ? [.isStaticText, .isHeader] : .isStaticText)
    }

    /// Symbole, couleur et ce que VoiceOver en dit (rien pour le chevron des titres, purement visuel).
    private var symbol: (name: String, color: Color, spoken: String?)? {
        switch line.kind {
        case .section: return ("chevron.forward", .primary, nil)
        case .output: return nil
        case .info: return ("info.circle.fill", StatusTone.activity.ink, tr("Information"))
        case .success: return ("checkmark.circle.fill", StatusTone.success.ink, tr("Réussi"))
        case .error: return ("exclamationmark.triangle.fill", StatusTone.problem.ink, tr("Erreur"))
        }
    }
}

enum SettingsTab: CaseIterable {
    case updates, application, ignored
}

/// Section « Réglages » de la fenêtre principale. En onglets : une seule colonne demanderait de défiler
/// sur plus de deux hauteurs de fenêtre à la taille minimale.
struct SettingsView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var icons = IconStore.shared
    @ObservedObject private var ui = WindowState.shared
    @ObservedObject private var permissions = PermissionStore.shared

    /// Au-delà, l'interrupteur s'éloigne trop de son libellé.
    private static let maxWidth: CGFloat = 720

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("Réglages"), selection: $ui.settingsTab) {
                ForEach(SettingsTab.allCases, id: \.self) { Text(title($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 12)
            Form {
                switch ui.settingsTab {
                case .updates: updates
                case .application: application
                case .ignored: ignored
                }
            }
            .formStyle(.grouped)
            .frame(maxWidth: Self.maxWidth)
            // Chaque onglet s'ouvre en haut, même si le précédent avait défilé.
            .id(ui.settingsTab)
        }
        .frame(maxWidth: .infinity)
    }

    private func title(_ tab: SettingsTab) -> String {
        switch tab {
        case .updates: return tr("Mises à jour")
        case .application: return tr("Application")
        case .ignored:
            let count = model.ignored.count + model.handoverIgnored.count
            return count == 0 ? tr("Ignorés") : tr("Ignorés (%d)", count)
        }
    }

    // MARK: Onglets

    @ViewBuilder private var updates: some View {
        Section(tr("Vérification")) {
            Toggle(tr("Rechercher les mises à jour automatiquement"), isOn: $model.autoCheck)
            Picker(tr("Fréquence"), selection: $model.checkInterval) {
                ForEach(CheckInterval.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(!model.autoCheck)
            Toggle(tr("Notifier les mises à jour disponibles et installées"),
                   isOn: $model.notifyNewUpdates)
        }
        Section(tr("Installation")) {
            // L'explication sous le libellé, dans la même ligne que son interrupteur
            // (et non dans une ligne à part, séparée par un filet).
            Toggle(isOn: $model.autoUpgrade) {
                Text(tr("Mettre à jour automatiquement les paquets non utilisés"))
                Text(tr("Sauf les paquets ignorés ou épinglés. Ceux qui demandent le mot de passe administrateur ne passent que dans les 15 minutes qui suivent sa saisie."))
            }
            Picker(selection: $model.releaseDelay) {
                ForEach(ReleaseDelay.allCases) { Text($0.label).tag($0) }
            } label: {
                Text(tr("Attendre avant de mettre à jour une app"))
                Text(model.releaseDelay == .none
                     ? tr("Vous recevez les corrections de sécurité au plus tôt, mais aussi une version infectée si personne ne l'a encore repérée.")
                     : tr("Une version infectée a le temps d'être repérée et retirée. Les corrections de sécurité arrivent plus tard, sauf si vous cliquez sur « Mettre à jour maintenant »."))
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $model.downloadAhead) {
                Text(tr("Télécharger en avance avant l'installation, quand c'est possible"))
                Text(tr("Sans délai, dès qu'une mise à jour est trouvée ; avec un délai, 15 minutes avant la fin de l'attente. L'installation commence alors sans attendre le téléchargement."))
            }
            Toggle(isOn: $model.quitAndRelaunch) {
                Text(tr("Fermer puis relancer les apps ouvertes"))
                Text(tr("Toujours avec votre accord. Sans cette option, les apps ouvertes ne sont pas mises à jour."))
            }
            Toggle(isOn: $model.restartServices) {
                Text(tr("Redémarrer un service après sa mise à jour"))
                Text(tr("Sans redémarrage, un service continue de tourner avec l'ancienne version."))
            }
        }
    }

    @ViewBuilder private var application: some View {
        Section(tr("Démarrage")) {
            Toggle(tr("Lancer à l'ouverture de session"), isOn: Binding(
                get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
            Toggle(tr("Ouvrir la fenêtre au lancement"), isOn: $model.openWindowAtLaunch)
        }
        Section(tr("Apparence")) {
            Toggle(tr("Afficher l'icône dans le Dock"), isOn: $model.showInDock)
            Picker(tr("Chope de la barre des menus"), selection: $model.amberMug) {
                Text(tr("Ambrée")).tag(true)
                Text(tr("Monochrome")).tag(false)
            }
            .pickerStyle(.segmented)
            Picker(selection: $model.badgeColor) {
                ForEach(BadgeColor.allCases) { Text($0.label).tag($0) }
            } label: {
                Text(tr("Couleur de la pastille"))
                Text(tr("Le nombre de mises à jour, sur la chope de la barre des menus et sur l'icône du Dock."))
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $icons.downloadSiteIcons) {
                Text(tr("Télécharger les icônes des apps depuis leur site"))
                Text(tr("Vie privée : chaque site reçoit une demande de votre Mac. Sans cette option, une icône générique s'affiche."))
            }
        }
        Section {
            permissionRow(tr("Gestion des apps"),
                          detail: tr("Pour modifier une app installée, par exemple quand vous la confiez à Homebrew."),
                          granted: permissions.appManagement, permission: .appManagement)
            permissionRow(tr("Accès complet au disque"),
                          detail: tr("Pour effacer toutes les données d'une app que vous désinstallez : macOS protège certains de leurs dossiers."),
                          granted: permissions.fullDiskAccess, permission: .fullDiskAccess)
        } header: {
            Text(tr("Autorisations"))
        } footer: {
            Text(tr("Aucune n'est obligatoire : quand une opération en a besoin, Brasseur vous le dit. Si Brasseur n'est pas dans la liste de Réglages Système, ajoutez-le avec le bouton +."))
                .foregroundStyle(.secondary)
        }
        .task { permissions.refresh() }
        Section(tr("Liste d'apps")) {
            LabeledContent {
                HStack {
                    Button(tr("Exporter…")) { AppListTransfer.shared.export() }
                    Button(tr("Importer…")) { AppListTransfer.shared.open() }
                }
                .disabled(model.runner == nil)
            } label: {
                Text(tr("Les mêmes apps sur un autre Mac"))
                Text(tr("Exportez la liste ici, puis importez-la avec Brasseur sur l'autre Mac. Un Brewfile marche aussi : vous pouvez le glisser sur la fenêtre."))
            }
        }
        Section(tr("À propos")) {
            LabeledContent(tr("Version")) {
                HStack {
                    Text(AppDelegate.version)
                    Button(tr("Voir les nouveautés")) { ui.section = .whatsNew }
                        .buttonStyle(.link)
                }
            }
            if let runner = model.runner {
                LabeledContent("Homebrew", value: runner.brewPath)
            }
        }
    }

    @ViewBuilder private var ignored: some View {
        Section(tr("Paquets ignorés")) {
            if model.ignored.isEmpty {
                Text(tr("Aucun. Pour ignorer les mises à jour d'un paquet : clic droit sur sa ligne, puis « Ignorer les mises à jour »."))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.ignored.sorted(), id: \.self) { id in
                    // Le nom affiché ailleurs (« Docker Desktop »), ou l'identifiant si le paquet n'est plus installé.
                    ignoredRow(model.packages.first { $0.id == id }?.title
                               ?? id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? id,
                               action: tr("Ne plus ignorer"), label: "Ne plus ignorer %@") { model.clearIgnored(id) }
                }
            }
        }
        // Affichée seulement quand elle sert : sinon rien ne dit de quelles apps il s'agit.
        if !model.handoverIgnored.isEmpty {
            Section(tr("Apps à ne pas confier à Homebrew")) {
                ForEach(model.handoverIgnored.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }, id: \.key) { id, name in
                    ignoredRow(name, action: tr("Proposer à nouveau"), label: "Proposer à nouveau %@") { model.clearHandoverIgnored(id) }
                }
            }
        }
    }

    /// `granted` à nil : macOS ne permet pas de le savoir ; le bouton reste proposé.
    private func permissionRow(_ title: String, detail: String, granted: Bool?, permission: Permission) -> some View {
        LabeledContent {
            if granted == true {
                Label(tr("Autorisé"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(StatusTone.success.ink)
            } else {
                HStack {
                    if granted == nil { Text(tr("Impossible à vérifier")).foregroundStyle(.secondary) }
                    Button(granted == nil ? tr("Ouvrir le réglage…") : tr("Autoriser…")) { permission.openSettings() }
                        .controlSize(.small)
                        .accessibilityLabel(granted == nil ? tr("Ouvrir le réglage « %@ »", title)
                                                           : tr("Autoriser Brasseur dans « %@ »", title))
                }
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    /// `label` : le même bouton pour VoiceOver, avec le nom de l'app.
    private func ignoredRow(_ name: String, action: String, label: String, perform: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            Button(action, action: perform).controlSize(.small)
                .accessibilityLabel(tr(label, name))
        }
    }
}
