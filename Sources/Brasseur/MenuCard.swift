import AppKit
import SwiftUI

/// Ce que dit la carte en haut du menu, et l'action la plus utile du moment.
struct CardState: Equatable {
    enum Tone { case neutral, working, upToDate, problem }
    enum Action: Equatable {
        case check, stop, upgradeAll, retry(Set<String>)

        var label: String {
            switch self {
            case .check: return tr("Rechercher")
            case .stop: return tr("Arrêter")
            case .upgradeAll: return tr("Tout mettre à jour")
            case .retry: return tr("Réessayer")
            }
        }
        /// Même raccourci que dans le menu Brew, écrit dans le bouton.
        var shortcut: String? {
            switch self {
            case .check: return "⌘R"
            case .stop: return "⌘."
            case .upgradeAll, .retry: return nil
            }
        }
    }

    var title = ""
    var detail = ""
    var tone = Tone.neutral
    var mug = MugState()
    var action: Action?

    /// Niveau montré quand le travail n'a pas d'avancement connu (recherche, nettoyage…).
    private static let unknownLevel = 0.22

    @MainActor init(_ model: AppModel) {
        if let task = model.currentTask ?? model.pendingTasks.first {
            tone = .working
            action = .stop
            mug = MugState(level: Self.unknownLevel, lively: true)
            let download = DownloadMeter.shared.state
            if let progress = model.progress, !progress.items.isEmpty {
                mug.level = progress.fraction(download: progress.downloadingID == nil ? nil : download?.fraction)
                if let item = progress.current {
                    title = tr("Mise à jour de %@", item.title)
                    let step = item.step == .waiting ? tr("Téléchargement") : tr("Installation")
                    var parts = [step]
                    if progress.items.count > 1 { parts.append(tr("%d sur %d", progress.position, progress.items.count)) }
                    detail = parts.joined(separator: " · ")
                    // Sur sa ligne : à la suite, le texte serait coupé au milieu des tailles.
                    if item.step == .waiting, let download { detail += "\n" + download.text }
                } else {
                    // Tout est installé : Brasseur relit les versions.
                    title = tr("Lecture des paquets…")
                }
            } else {
                // « Recherche de mises à jour (brew update) » : la commande va sur la seconde ligne.
                let parts = task.split(separator: "(", maxSplits: 1).map(String.init)
                title = parts[0].trimmingCharacters(in: .whitespaces)
                detail = parts.count > 1 ? parts[1].replacingOccurrences(of: ")", with: "") : ""
                if let download {
                    detail = tr("Téléchargement") + "\n" + download.text
                    if let fraction = download.fraction { mug.level = max(Self.unknownLevel, fraction) }
                }
            }
        } else if !model.loaded {
            if let error = model.loadError {
                title = tr("Impossible de lire les paquets")
                detail = error
                tone = .problem
                mug.mark = .failure
                action = model.runner == nil ? nil : .check
            } else {
                title = tr("Lecture des paquets…")
                tone = .working
                mug = MugState(level: Self.unknownLevel, lively: true)
            }
        } else if !model.isOnline {
            title = tr("Hors ligne")
            detail = tr("Vérifications en pause")
            tone = .problem
            mug.mark = .offline
        } else if !model.failedPackages.isEmpty, let failure = model.upgradeFailure {
            let failed = model.failedPackages
            title = failed.count == 1 ? tr("%@ n'a pas été mis à jour", failed[0].title)
                : tr("%d paquets n'ont pas été mis à jour", failed.count)
            var parts = [failure.downloadCut ? tr("Téléchargement coupé.") : tr("La raison est dans le journal.")]
            if let date = failure.retryAt, date > Date() {
                parts.append(tr("Nouvel essai à %@.", date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))))
            }
            detail = parts.joined(separator: " ")
            tone = .problem
            mug.mark = .failure
            action = .retry(Set(failed.map(\.id)))
        } else if let error = model.lastCheckError {
            title = tr("La vérification a échoué")
            detail = error
            tone = .problem
            mug.mark = .failure
            action = .check
        } else {
            let count = model.pendingCount
            detail = model.lastCheck.map { tr("Vérifié %@", relativeDate($0)) } ?? tr("Pas encore vérifié")
            if count > 0 {
                title = trn(count, "%d mise à jour disponible", "%d mises à jour disponibles")
                action = .upgradeAll
            } else {
                title = model.nothingToInstallTitle
                if let waiting = model.waitingSummary { detail = waiting }
                tone = .upToDate
                mug.level = 1
                action = .check
            }
        }
    }
}

/// Une ligne de paquet du menu.
struct MenuPackage: Identifiable, Equatable {
    enum Tag: Equatable {
        case queued, running, done, failed, inUse, admin
        /// Attend la fin du délai (« dans 2 jours »).
        case waiting(String)
        /// Formule qui attend celle-ci pour ne pas la casser (« attend node »).
        case held(String)
        /// Cette app, une fois la ligne choisie : le clic passe outre le délai.
        case upgradeNow
    }
    var package: BrewPackage
    var tags: [Tag]
    var id: String { package.id }
    /// Un clic ne fait rien sur un paquet déjà à jour, en cours ou dans la file.
    var isSelectable: Bool { !tags.contains { $0 == .done || $0 == .running || $0 == .queued } }
    var isWaiting: Bool { tags.contains { if case .waiting = $0 { true } else { false } } }
}

/// Contenu vivant du menu : les vues se mettent à jour pendant qu'il est ouvert.
@MainActor
final class MenuStore: ObservableObject {
    @Published var card: CardState
    @Published var packages: [MenuPackage] = []
    /// Ligne sous le pointeur ou choisie avec les flèches.
    @Published var highlighted: String?

    init(_ model: AppModel) { card = CardState(model) }
}

struct MenuCard: View {
    static let id = "card"
    static let height: CGFloat = 108

    @ObservedObject var store: MenuStore
    let perform: (CardState.Action) -> Void

    var body: some View {
        let card = store.card
        HStack(spacing: 15) {
            BeerMug(state: card.mug, side: 66).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(card.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                if !card.detail.isEmpty {
                    Text(card.detail)
                        .font(.system(size: 12)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 1)
                }
                if let action = card.action {
                    Button { perform(action) } label: {
                        HStack(spacing: 6) {
                            Text(action.label)
                            if let shortcut = action.shortcut { Text(shortcut).opacity(0.75).accessibilityHidden(true) }
                        }
                    }
                    .buttonStyle(CardButtonStyle(prominent: isProminent(action), focused: store.highlighted == Self.id))
                    .padding(.top, 8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            ZStack {
                tint(card.tone)
                BeerWave(state: .init(level: card.mug.level, lively: card.mug.lively, visible: card.tone == .working))
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .padding(.horizontal, 5)
        .padding(.bottom, 4)
        .help(card.detail)
    }

    private func isProminent(_ action: CardState.Action) -> Bool {
        switch action {
        case .upgradeAll, .retry: return true
        case .check, .stop: return false
        }
    }

    /// Couleurs de StatusTone, en fond léger.
    private func tint(_ tone: CardState.Tone) -> Color {
        switch tone {
        case .neutral: return Color.primary.opacity(0.06)
        case .working: return StatusTone.activity.fill(0.13)
        case .upToDate: return StatusTone.success.fill(0.13)
        case .problem: return StatusTone.problem.fill(0.12)
        }
    }
}

/// Les boutons standard deviennent gris quand l'app n'est pas active, ce qui est toujours le cas ici.
private struct CardButtonStyle: ButtonStyle {
    let prominent: Bool
    /// Carte choisie avec les flèches : Entrée déclenche ce bouton.
    let focused: Bool
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 13)
            .frame(height: 27)
            .background {
                ZStack {
                    Capsule().fill(prominent ? Color.accentColor : Color.primary.opacity(hovering ? 0.17 : 0.11))
                    if prominent, hovering { Capsule().fill(.black.opacity(0.12)) }
                    if configuration.isPressed { Capsule().fill(.black.opacity(0.15)) }
                }
            }
            .overlay { if focused { Capsule().strokeBorder(Color.accentColor, lineWidth: 2).padding(-3) } }
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

struct MenuPackageRow: View {
    static let height: CGFloat = 24

    @ObservedObject var store: MenuStore
    /// Place du paquet dans store.packages ; au-delà de la liste, la ligne est masquée.
    let index: Int

    var body: some View {
        if store.packages.indices.contains(index) {
            let item = store.packages[index]
            let selected = store.highlighted == item.id && item.isSelectable
            let skipsWait = selected && item.isWaiting
            HStack(spacing: 6) {
                PackageIcon(kind: item.package.kind, appPath: item.package.appPaths.first,
                            homepage: item.package.homepage, size: 16)
                Text(item.package.title).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                // Sans la version, qui serait coupée : elle est dans l'info-bulle.
                if !skipsWait {
                    Text(item.package.shortVersions.latest)
                        .monospacedDigit().lineLimit(1)
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
                Spacer(minLength: 8)
                ForEach(Array((skipsWait ? [.upgradeNow] : item.tags).enumerated()), id: \.offset) {
                    MenuTag(tag: $1, selected: selected)
                }
            }
            .font(.system(size: NSFont.menuFont(ofSize: 0).pointSize))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.leading, 9).padding(.trailing, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: .selectedContentBackgroundColor))
                }
            }
            .padding(.horizontal, 5)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct MenuTag: View {
    let tag: MenuPackage.Tag
    let selected: Bool

    var body: some View {
        let look = look
        HStack(spacing: 3) {
            if tag == .running { SpinningSymbol(name: look.symbol ?? "") }
            else if let symbol = look.symbol { Image(systemName: symbol).imageScale(.small) }
            Text(look.text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(selected ? Color.white : look.tone.ink)
        .padding(.horizontal, 7).padding(.vertical, 1.5)
        .background(Capsule().fill(selected ? Color.white.opacity(0.22) : look.tone.fill()))
        .fixedSize()
    }

    /// Mêmes mots et mêmes couleurs que les pastilles de la fenêtre.
    private var look: (text: String, symbol: String?, tone: StatusTone) {
        switch tag {
        case .queued: return (tr("en attente"), nil, .activity)
        case .running: return (tr("en cours"), "arrow.triangle.2.circlepath", .activity)
        case .done: return (tr("à jour"), "checkmark", .success)
        case .failed: return (tr("échec"), "exclamationmark.triangle", .problem)
        case .inUse: return (tr("utilisé"), nil, .running)
        case .admin: return (tr("admin"), "lock", .neutral)
        case .waiting(let remaining): return (remaining, "hourglass", .neutral)
        case .held(let cause): return (tr("attend %@", cause), "hourglass", .neutral)
        case .upgradeNow: return (tr("Mettre à jour maintenant"), nil, .neutral)
        }
    }
}

private struct SpinningSymbol: View {
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: name).imageScale(.small)
            .symbolEffect(.rotate, options: .repeating, isActive: !reduceMotion)
    }
}

/// Vue SwiftUI dans une ligne de menu, qui en garde le comportement : un relâchement du bouton
/// de la souris déclenche la ligne, même après un appui maintenu depuis la barre des menus.
final class MenuRowView: NSHostingView<MenuPackageRow> {
    var onClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick?() }
}
