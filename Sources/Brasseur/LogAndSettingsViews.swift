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

struct SettingsView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var icons = IconStore.shared

    private func ignoredRow(_ name: String, remove: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            Button(tr("Retirer"), action: remove).controlSize(.small)
                .accessibilityLabel(tr("Retirer %@", name))
        }
    }

    var body: some View {
        Form {
            Section(tr("Vérification")) {
                Toggle(tr("Rechercher les mises à jour automatiquement"), isOn: $model.autoCheck)
                Picker(tr("Fréquence"), selection: $model.checkIntervalHours) {
                    Text(tr("Toutes les heures")).tag(1.0)
                    Text(tr("Toutes les 3 heures")).tag(3.0)
                    Text(tr("Toutes les 6 heures")).tag(6.0)
                    Text(tr("Toutes les 12 heures")).tag(12.0)
                    Text(tr("Une fois par jour")).tag(24.0)
                }
                .disabled(!model.autoCheck)
                Toggle(tr("Notifier les mises à jour disponibles et installées"),
                       isOn: $model.notifyNewUpdates)
            }
            Section(tr("Mise à jour")) {
                // L'explication sous le libellé, dans la même ligne que son interrupteur
                // (et non dans une ligne à part, séparée par un filet).
                Toggle(isOn: $model.autoUpgrade) {
                    Text(tr("Mettre à jour automatiquement les paquets non utilisés"))
                    Text(tr("Sauf les paquets ignorés, épinglés ou qui demandent le mot de passe administrateur."))
                }
                Picker(selection: $model.releaseDelay) {
                    ForEach(ReleaseDelay.allCases) { Text($0.label).tag($0) }
                } label: {
                    Text(tr("Attendre avant de mettre à jour une app"))
                    Text(model.releaseDelay == .none
                         ? tr("Vous recevez les corrections de sécurité au plus tôt, mais aussi une version infectée si personne ne l'a encore repérée.")
                         : tr("Ce délai laisse le temps de repérer et de retirer une version infectée. En contrepartie, les corrections de sécurité urgentes arrivent plus tard. Pour ne pas attendre, cliquez sur « Mettre à jour maintenant »."))
                }
                .pickerStyle(.segmented)
                Toggle(isOn: $model.quitAndRelaunch) {
                    Text(tr("Fermer puis relancer les apps ouvertes"))
                    Text(tr("Brasseur vous demande toujours avant de fermer une app. Option désactivée : les apps ouvertes ne sont pas mises à jour."))
                }
                Toggle(isOn: $model.restartServices) {
                    Text(tr("Redémarrer un service après sa mise à jour"))
                    Text(tr("Sans redémarrage, un service continue de tourner avec l'ancienne version."))
                }
            }
            Section(tr("Application")) {
                Toggle(tr("Afficher l'icône dans le Dock"), isOn: $model.showInDock)
                Picker(tr("Chope de la barre des menus"), selection: $model.amberMug) {
                    Text(tr("Ambrée")).tag(true)
                    Text(tr("Monochrome")).tag(false)
                }
                .pickerStyle(.segmented)
                Toggle(tr("Ouvrir la fenêtre au lancement"), isOn: $model.openWindowAtLaunch)
                Toggle(tr("Lancer à l'ouverture de session"), isOn: Binding(
                    get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                Toggle(isOn: $icons.downloadSiteIcons) {
                    Text(tr("Télécharger les icônes depuis le site des projets"))
                    Text(tr("Vie privée : chaque site reçoit une demande de votre Mac. Option désactivée : une icône générique."))
                }
            }
            Section(tr("Paquets ignorés")) {
                if model.ignored.isEmpty {
                    Text(tr("Aucun. Pour ignorer les mises à jour d'un paquet : clic droit sur sa ligne, puis « Ignorer les mises à jour »."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.ignored.sorted(), id: \.self) { id in
                        // Le nom affiché ailleurs (« Docker Desktop »), ou l'identifiant si le paquet n'est plus installé.
                        ignoredRow(model.packages.first { $0.id == id }?.title
                                   ?? id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? id) { model.clearIgnored(id) }
                    }
                }
            }
            // Affichée seulement quand elle sert : sinon rien ne dit de quelles apps il s'agit.
            if !model.handoverIgnored.isEmpty {
                Section(tr("Apps à ne plus proposer de confier à Homebrew")) {
                    ForEach(model.handoverIgnored.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }, id: \.key) { id, name in
                        ignoredRow(name) { model.clearHandoverIgnored(id) }
                    }
                }
            }
            Section(tr("À propos")) {
                LabeledContent(tr("Version"), value: AppDelegate.version)
                if let runner = model.runner {
                    LabeledContent("Homebrew", value: runner.brewPath)
                }
                if let url = HelpCommands.siteURL(en: "/", fr: "/fr/") {
                    Link(tr("Site de Brasseur"), destination: url)
                }
            }
        }
        .formStyle(.grouped)
        // Assez large pour que les explications tiennent en peu de lignes, assez haut pour montrer
        // Vérification, Mise à jour et Application sans défiler (720 tient sur un écran de 800 points) ;
        // les paquets ignorés et Homebrew, consultés rarement, sont en dessous.
        .frame(width: 560, height: 720)
    }
}
