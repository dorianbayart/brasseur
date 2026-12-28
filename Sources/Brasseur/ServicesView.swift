import AppKit
import SwiftUI

/// Section « Services » : les services des formules, leur état, leurs ports, et de quoi les piloter.
struct ServicesView: View {
    @ObservedObject private var services = ServicesModel.shared
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var ui = WindowState.shared
    @State private var selection = Set<String>()

    var body: some View {
        let list = services.services
        VStack(spacing: 0) {
            header(list).padding(16)

            Table(list, selection: $selection) {
                TableColumn(tr("Nom")) { s in ServiceNameCell(service: s) }
                    .width(min: 140, ideal: 200, max: 280)
                TableColumn(tr("État")) { s in ChipCell(chips: ServiceChips.chips(for: s)) }
                    .width(min: 40, ideal: 130, max: 220)
                TableColumn(tr("Ports")) { s in
                    Text(!s.portsKnown ? tr("Inconnus") : s.ports.isEmpty ? "—" : s.portsText)
                        .monospacedDigit()
                        .foregroundStyle(s.ports.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                        .help(s.portsKnown ? s.ports.map(\.help).joined(separator: "\n") : BrewService.portsUnknownHelp)
                }
                .width(min: 100, ideal: 110, max: 200)
                TableColumn(tr("Lancement")) { s in
                    Text(launchText(s)).foregroundStyle(.secondary).lineLimit(1).help(launchText(s))
                }
                .width(min: 150, ideal: 175, max: 220)
                TableColumn("") { s in ServiceActionCell(service: s) }
                    .width(min: 120, ideal: 130, max: 150)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if ids.count == 1, let id = ids.first, let s = services.service(id) {
                    ServiceActionsMenu(service: s, includesMain: true)
                }
            } primaryAction: { ids in
                selection = ids
                if ids.count == 1 { ui.revealInspector() }
            }
            .overlay {
                if list.isEmpty {
                    if services.loaded {
                        EmptyState(title: nil, systemImage: "gearshape.2",
                                   message: tr("Aucune formule installée ne fournit de service."))
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
        }
        .inspector(isPresented: ui.inspectorBinding(hasItem: inspected != nil)) {
            Group {
                if let s = inspected { ServiceInspector(service: s) }
            }
            .brasseurInspectorWidth()
        }
        .onChange(of: selection.count == 1, initial: true) { _, one in ui.hasInspectedItem = one }
        .onChange(of: selection) { ui.selectionChanged() }
        .onAppear {
            // Option de lancement pour les tests : -selectService nom (jamais enregistrée).
            if let name = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["selectService"] as? String {
                services.revealed = name
            }
        }
        .onChange(of: services.revealed, initial: true) { _, name in
            guard let name else { return }
            selection = [name]
            ui.revealInspector()
            services.revealed = nil
        }
        // Tant que la section est affichée, l'état et les ports suivent ce qui se passe hors de Brasseur.
        .task {
            services.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                if NSApp.isActive { services.refresh() }
            }
        }
    }

    private var inspected: BrewService? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return services.service(id)
    }

    private func header(_ list: [BrewService]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("Services")).font(.title2.weight(.semibold))
            Text(list.isEmpty ? tr("Les programmes que des formules font tourner en arrière-plan : bases de données, serveurs…")
                              : tr("%d en marche sur %d. Ce sont les programmes que des formules font tourner en arrière-plan.",
                                   services.runningCount, list.count))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func launchText(_ s: BrewService) -> String {
        guard s.registered else { return tr("À la main") }
        return s.system ? tr("Démarrage du Mac") : tr("Ouverture de session")
    }
}

/// Nom du service, avec la description de sa formule.
private struct ServiceNameCell: View {
    @ObservedObject private var model = AppModel.shared
    let service: BrewService

    var body: some View {
        let package = model.installedPackage(.formula, service.name)
        NameCell(icon: package?.icon ?? PackageIcon(kind: .formula), title: service.name, identifier: nil,
                 desc: package?.desc ?? "", help: service.command ?? service.label)
    }
}

/// Pastilles d'état d'un service, avec les mêmes couleurs que celles des paquets.
enum ServiceChips {
    @MainActor static func chips(for s: BrewService) -> [Chip] {
        var chips: [Chip] = []
        if let action = ServicesModel.shared.busy[s.name] {
            chips.append(Chip(text: action.progress, symbol: "arrow.triangle.2.circlepath", tone: .activity, help: action.title(s)))
        } else {
            switch s.state {
            case .running: chips.append(Chip(text: s.stateLabel, symbol: "play.circle.fill", tone: .running, help: s.stateHelp))
            case .failed: chips.append(Chip(text: s.stateLabel, symbol: "exclamationmark.triangle.fill", tone: .problem, help: s.stateHelp))
            case .stopped: chips.append(Chip(text: s.stateLabel, symbol: "stop.circle", tone: .neutral, help: s.stateHelp))
            case .onDemand: chips.append(Chip(text: s.stateLabel, symbol: "bolt.circle", tone: .neutral, help: s.stateHelp))
            case .scheduled: chips.append(Chip(text: s.stateLabel, symbol: "clock", tone: .neutral, help: s.stateHelp))
            case .unknown: chips.append(Chip(text: s.stateLabel, symbol: "questionmark.circle", tone: .neutral, help: s.stateHelp))
            }
        }
        if s.system {
            chips.append(Chip(text: tr("système"), symbol: "lock.fill", tone: .neutral,
                              help: tr("Démarré avec sudo : il tourne pour tout le Mac, et le piloter demande le mot de passe administrateur")))
        }
        return chips
    }
}

/// Le bouton principal (Démarrer ou Arrêter) et les autres actions, ou l'opération en cours.
private struct ServiceActionCell: View {
    @ObservedObject private var services = ServicesModel.shared
    @ObservedObject private var model = AppModel.shared
    let service: BrewService

    var body: some View {
        if let action = services.busy[service.name] {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(action.progress).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        } else {
            HStack(spacing: 8) {
                ServiceMainButton(service: service, prominent: false)
                Spacer(minLength: 0)
                Menu { ServiceActionsMenu(service: service, includesMain: false) } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden)
                    .fixedSize()
                    .help(tr("Autres actions"))
                    .accessibilityLabel(tr("Autres actions pour %@", service.name))
            }
        }
    }
}

/// Démarrer un service arrêté, arrêter un service chargé.
private struct ServiceMainButton: View {
    @ObservedObject private var services = ServicesModel.shared
    @ObservedObject private var model = AppModel.shared
    let service: BrewService
    let prominent: Bool

    var body: some View {
        let stop = service.loaded
        Button(stop ? tr("Arrêter") : tr("Démarrer")) {
            services.perform(stop ? .stop : .start, on: service)
        }
        .buttonStyle(.bordered)
        .controlSize(prominent ? .regular : .small)
        .disabled(services.isLocked(service))
        .help(help(stop: stop))
        .accessibilityLabel(stop ? tr("Arrêter %@", service.name) : tr("Démarrer %@", service.name))
    }

    private func help(stop: Bool) -> String {
        if stop {
            return service.registered
                ? (service.system ? tr("L'arrête maintenant. Il se relancera au prochain démarrage du Mac.")
                                  : tr("L'arrête maintenant. Il se relancera à la prochaine ouverture de session."))
                : tr("L'arrête maintenant.")
        }
        return service.registered ? tr("Le démarre maintenant.")
            : tr("Le démarre maintenant, sans le lancer à l'ouverture de session.")
    }
}

/// Les actions d'un service : clic droit sur sa ligne, bouton « … », et inspecteur.
struct ServiceActionsMenu: View {
    @ObservedObject private var services = ServicesModel.shared
    let service: BrewService
    /// Avec Démarrer ou Arrêter (clic droit) ; sans, à côté du bouton qui les porte déjà.
    let includesMain: Bool

    var body: some View {
        let locked = services.isLocked(service)
        if includesMain {
            if service.loaded {
                Button(tr("Arrêter")) { services.perform(.stop, on: service) }.disabled(locked)
            } else {
                Button(tr("Démarrer")) { services.perform(.start, on: service) }.disabled(locked)
            }
        }
        if service.loaded {
            Button(tr("Redémarrer")) { services.perform(.restart, on: service) }.disabled(locked)
        }
        ServiceLaunchControl(service: service, style: .menu)
        Divider()
        Button(tr("Voir le journal")) { services.openLog(service) }
            .disabled(service.logFiles.isEmpty)
        Button(tr("Afficher le fichier du service dans le Finder")) { services.showFile(service) }
            .disabled(service.file.map { !FileManager.default.fileExists(atPath: $0) } ?? true)
    }
}

/// Le lancement à l'ouverture de session (ou au démarrage du Mac) : une case quand brew sait la changer,
/// sinon « Démarrer et lancer à chaque ouverture de session » (brew n'inscrit un service qu'en le démarrant).
private struct ServiceLaunchControl: View {
    enum Style { case menu, inspector }
    @ObservedObject private var services = ServicesModel.shared
    let service: BrewService
    let style: Style

    var body: some View {
        let locked = services.isLocked(service)
        switch service.launchControl {
        case .none:
            EmptyView()
        case .startAndLaunch:
            Button(tr("Démarrer et lancer à chaque ouverture de session")) {
                services.perform(.launchAtLogin, on: service)
            }
            .disabled(locked)
            .help(tr("Le démarre maintenant, puis à chaque ouverture de session."))
        case .toggle(let on):
            let toggle = Toggle(service.launchSettingLabel, isOn: Binding(
                get: { on },
                set: { services.perform($0 ? .launchAtLogin : .noLaunchAtLogin, on: service) }))
                .disabled(locked)
                .help(service.launchHelp)
            if style == .inspector { toggle.toggleStyle(.checkbox) } else { toggle }
        }
    }
}

/// Inspecteur d'un service : état, actions, ports, fichiers.
private struct ServiceInspector: View {
    @ObservedObject private var services = ServicesModel.shared
    @ObservedObject private var model = AppModel.shared
    let service: BrewService

    var body: some View {
        let package = model.installedPackage(.formula, service.name)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        PackageIcon(kind: .formula, homepage: package?.homepage, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(service.name).font(.title3.weight(.semibold)).textSelection(.enabled)
                            Text(tr("Service · %@", service.label))
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                .help(service.label)
                        }
                    }
                    FlowLayout(spacing: 4) {
                        let chips = ServiceChips.chips(for: service)
                        ForEach(chips.indices, id: \.self) { chips[$0] }
                    }
                }

                if let action = services.busy[service.name] {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(action.title(service)).foregroundStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            ServiceMainButton(service: service, prominent: true)
                            if service.loaded {
                                Button(tr("Redémarrer")) { services.perform(.restart, on: service) }
                                    .disabled(services.isLocked(service))
                            }
                        }
                        ServiceLaunchControl(service: service, style: .inspector)
                    }
                }

                if let desc = package?.desc, !desc.isEmpty {
                    Text(desc).fixedSize(horizontal: false, vertical: true)
                }

                InspectorSection {
                    InspectorField(tr("État")) { selectable(service.stateHelp) }
                    if !service.portsKnown {
                        InspectorField(tr("Ports")) { selectable(BrewService.portsUnknownHelp) }
                    } else if !service.ports.isEmpty {
                        InspectorField(tr("Ports")) { selectable(service.ports.map(\.help).joined(separator: "\n")) }
                    }
                    InspectorField(tr("Lancé par")) { selectable(owner) }
                    if let command = service.command, !command.isEmpty {
                        InspectorField(tr("Commande")) {
                            Text(command).font(.callout.monospaced()).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(service.logFiles, id: \.self) { path in
                        InspectorField(tr("Journal")) { pathRow(path, open: true) }
                    }
                    if let file = service.file, FileManager.default.fileExists(atPath: file) {
                        InspectorField(tr("Fichier du service")) { pathRow(file, open: false) }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var owner: String {
        if service.system { return tr("root (démarré avec sudo)") }
        if let owner = service.owner, owner != NSUserName() { return owner }
        return tr("Vous (%@)", NSUserName())
    }

    private func pathRow(_ path: String, open: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(path).textSelection(.enabled).lineLimit(1).truncationMode(.middle).help(path)
            if open {
                Button { NSWorkspace.shared.open(URL(fileURLWithPath: path)) } label: { Image(systemName: "doc.text.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help(tr("Ouvrir le journal"))
                    .accessibilityLabel(tr("Ouvrir le journal"))
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            } label: { Image(systemName: "folder") }
            .buttonStyle(.borderless)
            .help(tr("Afficher dans le Finder"))
            .accessibilityLabel(tr("Afficher dans le Finder"))
        }
    }

    private func selectable(_ value: String) -> some View {
        Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
