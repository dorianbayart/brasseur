import AppKit
import Combine
import Foundation
import Network
import ServiceManagement
import UserNotifications

/// État de l'application et toutes les opérations brew.
/// Les opérations qui modifient brew passent par une file : une seule à la fois, dans l'ordre demandé.
/// Dernière erreur à montrer dans le bandeau.
struct OperationError {
    let text: String
    /// L'autorisation de macOS qui règle le problème, quand c'en est une.
    var fix: Permission?
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let runner: BrewRunner?

    @Published private(set) var packages: [BrewPackage] = [] { didSet { heldCache = nil } }
    @Published private(set) var loaded = false
    @Published private(set) var loadError: String?
    @Published private(set) var isOnline = true
    @Published private(set) var currentTask: String?
    @Published private(set) var pendingTasks: [String] = []
    @Published private(set) var lastCheck: Date?
    @Published private(set) var lastCheckError: String?
    /// Homebrew réclame des outils d'Apple plus récents, jusqu'à leur mise à jour (voir AppleTools).
    @Published private(set) var appleTools: AppleTools?
    @Published var lastOperationError: OperationError?
    /// Paquets en cours de mise à jour (ou apps à confier, par leur chemin), et ceux qui attendent leur tour dans la file.
    @Published private(set) var activeIDs = Set<String>()
    @Published private(set) var queuedIDs = Set<String>()
    /// Avancement de la mise à jour en cours (nil pour toute autre opération).
    @Published private(set) var progress: UpgradeProgress?
    /// Échec de la dernière mise à jour, jusqu'au prochain essai.
    @Published private(set) var upgradeFailure: UpgradeFailure?
    /// Apps installées sans Homebrew, qu'il pourrait gérer (y compris celles qu'on ne veut plus voir proposées).
    @Published private var handoverFound: [HandoverApp] = [] { didSet { publishHasHandover() } }
    /// Apps en retard dont la version est trop récente pour le délai choisi.
    @Published private(set) var waits: [String: ReleaseWait] = [:]

    // MARK: Réglages (persistés)

    @Published var checkInterval: CheckInterval { didSet { defaults.set(checkInterval.rawValue, forKey: Keys.interval) } }
    @Published var autoCheck: Bool { didSet { defaults.set(autoCheck, forKey: Keys.autoCheck) } }
    @Published var restartServices: Bool { didSet { defaults.set(restartServices, forKey: Keys.restartServices) } }
    @Published var autoUpgrade: Bool {
        didSet { defaults.set(autoUpgrade, forKey: Keys.autoUpgrade); if autoUpgrade { maybeAutoUpgrade() } }
    }
    @Published var releaseDelay: ReleaseDelay {
        didSet {
            guard releaseDelay != oldValue else { return }
            defaults.set(releaseDelay.rawValue, forKey: Keys.releaseDelay)
            updateWaits()
            Task {
                await self.refreshReleaseDates()
                self.announcePending(notify: false)
            }
        }
    }
    /// Télécharger les mises à jour avant de les installer : 15 minutes avant la fin de l'attente d'une app,
    /// ou dès qu'elles sont trouvées s'il n'y a pas de délai.
    @Published var downloadAhead: Bool {
        didSet {
            guard downloadAhead != oldValue else { return }
            defaults.set(downloadAhead, forKey: Keys.downloadAhead)
            if downloadAhead { maybeDownloadAhead() } else { Task { await self.stopDownloadAhead() } }
        }
    }
    @Published var quitAndRelaunch: Bool { didSet { defaults.set(quitAndRelaunch, forKey: Keys.quitRelaunch) } }
    @Published var notifyNewUpdates: Bool {
        didSet {
            defaults.set(notifyNewUpdates, forKey: Keys.notify)
            if notifyNewUpdates { requestNotificationPermission() }
        }
    }
    @Published var showInDock: Bool { didSet { defaults.set(showInDock, forKey: Keys.dock); applyDockPolicy() } }
    /// Chope de la barre des menus : ambrée, ou de la couleur des autres icônes.
    @Published var amberMug: Bool { didSet { defaults.set(amberMug, forKey: Keys.amberMug) } }
    /// Couleur de la pastille du nombre de mises à jour, sur la chope et sur l'icône du Dock.
    @Published var badgeColor: BadgeColor { didSet { defaults.set(badgeColor.rawValue, forKey: Keys.badgeColor) } }
    @Published var openWindowAtLaunch: Bool { didSet { defaults.set(openWindowAtLaunch, forKey: Keys.openAtLaunch) } }
    @Published private(set) var ignored: Set<String> {
        didSet { heldCache = nil; defaults.set(Array(ignored), forKey: Keys.ignored); updateWaits() }
    }
    /// Apps à ne plus proposer de confier à Homebrew : identifiant de l'app, et son nom pour les réglages.
    @Published private(set) var handoverIgnored: [String: String] {
        didSet { defaults.set(handoverIgnored, forKey: Keys.handoverIgnored); publishHasHandover() }
    }

    static let checkLabel = tr("Recherche de mises à jour (brew update)")
    static func installLabel(_ name: String) -> String { tr("Installation de %@", name) }
    static let doctorLabel = tr("Diagnostic de Homebrew (brew doctor)")

    /// Texte de la demande de mot de passe : quelle(s) app(s), et de quelle version vers laquelle.
    static func upgradeDescription(_ p: BrewPackage) -> String {
        tr("Mise à jour de %@", p.title) + "\n" + p.versionChange
    }

    static func upgradeDescription(_ list: [BrewPackage]) -> String {
        list.count == 1 ? upgradeDescription(list[0]) : tr("Mise à jour de %@", list.map(\.title).joined(separator: ", "))
    }

    private enum Keys {
        static let interval = "checkIntervalHours", autoCheck = "autoCheck", learnedAdmin = "learnedAdmin"
        static let restartServices = "restartServices", quitRelaunch = "quitAndRelaunch", notify = "notifyNewUpdates"
        static let autoUpgrade = "autoUpgrade", lastCleanup = "lastCleanup", selfUpdateAttempt = "selfUpdateAttempt"
        static let dock = "showInDock", openAtLaunch = "openWindowAtLaunch", ignored = "ignored", lastCheck = "lastCheck"
        static let amberMug = "amberMenuBarMug", handoverIgnored = "handoverIgnored"
        static let badgeColor = "updateBadgeColor"
        static let releaseDelay = "releaseDelayHours", releaseRecords = "releaseRecords"
        static let downloadAhead = "downloadAhead"
    }

    private let defaults = UserDefaults.standard
    private var queueTail: Task<Void, Never>?
    private var generation = 0
    private var lastAttempt: Date?
    private var lastAttemptFailed = false
    /// Faux quand macOS ne montre plus les programmes lancés : plus rien ne se met à jour tout seul.
    private var usageKnown = true
    /// Dates des outils d'Apple quand Homebrew les a trouvés trop anciens.
    private var appleToolsDates: [Date?] = []
    private var checkQueued = false
    private var lastAutoRun: Date?
    private var lastSpotlightWarning: Date?
    /// Casks qui ont échoué faute de mot de passe : traités comme « admin » ensuite.
    private var learnedAdmin: Set<String> {
        didSet { defaults.set(Array(learnedAdmin), forKey: Keys.learnedAdmin) }
    }
    /// Échecs récents de la mise à jour automatique : pas de nouvel essai avant cette date.
    private var autoRetryAt: [String: Date] = [:]
    /// Mise à jour automatique reportée car le Mac est en veille : noté une fois au journal par veille.
    private var deferredWhileAsleep = false
    /// Dates de sortie des apps en retard.
    private var releases: ReleaseRecords {
        didSet { if releases != oldValue { defaults.set(try? JSONEncoder().encode(releases), forKey: Keys.releaseRecords) } }
    }
    private var releaseTask: Task<Void, Never>?
    /// Mises à jour à faire déjà annoncées, ou vues au lancement ; nil avant la première lecture des paquets.
    private var announced: Set<String>?
    /// Historique illisible : pas de nouvelle demande pour cette app avant cette date.
    private var releaseRetryAt: [String: Date] = [:]
    /// La dernière lecture des paquets donne toutes les apps en retard.
    private var outdatedKnown = false
    /// Fin d'attente déjà notée au journal, par app.
    private var loggedWaits: [String: Date] = [:]
    private var started = false
    /// Téléchargement en avance en cours, hors de la file : le paquet, et de quoi l'arrêter seul.
    private var aheadTask: Task<Void, Never>?
    private var aheadID: String?
    private var aheadHandle: BrewRunner.RunHandle?
    /// Version déjà téléchargée en avance, par paquet.
    private var downloadedAhead: [String: String] = [:]
    /// Échec d'un téléchargement en avance : pas de nouvel essai avant cette date.
    private var aheadRetryAt: [String: Date] = [:]
    /// Après « Arrêter », plus de téléchargement en avance avant cette date.
    private var aheadPausedUntil: Date?
    /// L'opération en cours dans la file laisse un téléchargement en avance tourner à côté : seule une mise à jour le permet.
    private var queueAllowsAhead = false
    /// Paquets que brew installe en ce moment, et ceux qui suivent dans la mise à jour en cours, dans l'ordre.
    private var installingIDs = Set<String>()
    private var upcomingIDs: [String] = []
    private var pathMonitor: NWPathMonitor?
    private var timers: [Timer] = []
    private var observers: [NSObjectProtocol] = []

    private init() {
        runner = BrewRunner()
        runner?.onSpotlightStall = { Task { @MainActor in AppModel.shared.spotlightStalled() } }
        defaults.register(defaults: [
            Keys.interval: CheckInterval.fourHours.rawValue, Keys.autoCheck: true, Keys.restartServices: true,
            Keys.quitRelaunch: true, Keys.notify: false, Keys.autoUpgrade: true, Keys.dock: true, Keys.openAtLaunch: true,
            Keys.amberMug: true, Keys.badgeColor: BadgeColor.amber.rawValue, Keys.downloadAhead: true,
        ])
        learnedAdmin = Set(defaults.stringArray(forKey: Keys.learnedAdmin) ?? [])
        checkInterval = CheckInterval(savedHours: defaults.double(forKey: Keys.interval))
        autoCheck = defaults.bool(forKey: Keys.autoCheck)
        restartServices = defaults.bool(forKey: Keys.restartServices)
        autoUpgrade = defaults.bool(forKey: Keys.autoUpgrade)
        downloadAhead = defaults.bool(forKey: Keys.downloadAhead)
        quitAndRelaunch = defaults.bool(forKey: Keys.quitRelaunch)
        notifyNewUpdates = defaults.bool(forKey: Keys.notify)
        showInDock = defaults.bool(forKey: Keys.dock)
        amberMug = defaults.bool(forKey: Keys.amberMug)
        badgeColor = BadgeColor(rawValue: defaults.string(forKey: Keys.badgeColor) ?? "") ?? .amber
        openWindowAtLaunch = defaults.bool(forKey: Keys.openAtLaunch)
        ignored = Set(defaults.stringArray(forKey: Keys.ignored) ?? [])
        handoverIgnored = defaults.dictionary(forKey: Keys.handoverIgnored) as? [String: String] ?? [:]
        lastCheck = defaults.object(forKey: Keys.lastCheck) as? Date
        releaseDelay = ReleaseDelay(rawValue: defaults.integer(forKey: Keys.releaseDelay)) ?? .none
        releases = defaults.data(forKey: Keys.releaseRecords).flatMap { try? JSONDecoder().decode(ReleaseRecords.self, from: $0) } ?? .init()
    }

    // MARK: Données dérivées

    var outdatedPackages: [BrewPackage] {
        packages.filter(\.outdated)
    }

    /// Paquets en retard, ni ignorés ni épinglés.
    private var wantedPackages: [BrewPackage] {
        outdatedPackages.filter { !ignored.contains($0.id) && !$0.pinned }
    }

    /// Paquets concernés par les mises à jour groupées : ceux-là, sauf les apps qui attendent la fin du délai,
    /// et les formules qui en casseraient une ignorée ou épinglée.
    var pendingPackages: [BrewPackage] {
        let held = heldByExcluded
        return wantedPackages.filter { waits[$0.id] == nil && held[$0.id] == nil }
    }
    var waitingPackages: [BrewPackage] { wantedPackages.filter { waits[$0.id] != nil } }

    /// Titre quand il n'y a rien à installer : avec une app en attente, « Tout est à jour » serait faux.
    var nothingToInstallTitle: String {
        waitingPackages.isEmpty && heldByExcluded.isEmpty ? tr("Tout est à jour") : tr("Rien à installer pour l'instant")
    }
    /// « 2 apps attendent la fin du délai. », ou nil si aucune n'attend.
    var waitingSummary: String? {
        let count = waitingPackages.count
        return count == 0 ? nil : trn(count, "%d app attend la fin du délai.", "%d apps attendent la fin du délai.")
    }

    var pendingCount: Int { pendingPackages.count }

    /// Ce que « Mettre à jour les paquets non utilisés » met à jour.
    var freePackages: [BrewPackage] {
        let held = heldPackages
        return pendingPackages.filter { !$0.inUse && held[$0.id] == nil }
    }

    // MARK: Formules liées (voir LinkedUpgrades)

    /// Formules qui attendent, et celle qu'elles pourraient casser en se mettant à jour avant elle. Gardé jusqu'au
    /// prochain changement des paquets : les tables et le menu le demandent pour chaque ligne.
    private var heldCache: (all: [String: BrewPackage], byExcluded: [String: BrewPackage])?
    private var heldNow: (all: [String: BrewPackage], byExcluded: [String: BrewPackage]) {
        if let heldCache { return heldCache }
        let now = (all: held(whileStaying: { self.isExcluded($0) || $0.inUse }), byExcluded: held(whileStaying: isExcluded))
        heldCache = now
        return now
    }
    /// À cause d'une formule utilisée, ignorée ou épinglée.
    var heldPackages: [String: BrewPackage] { heldNow.all }
    /// À cause d'une formule ignorée ou épinglée : « Tout mettre à jour » les laisse aussi de côté.
    private var heldByExcluded: [String: BrewPackage] { heldNow.byExcluded }

    private func isExcluded(_ p: BrewPackage) -> Bool { ignored.contains(p.id) || p.pinned }

    /// Ce qui doit attendre si ces paquets en retard ne sont pas mis à jour.
    private func held(whileStaying stays: (BrewPackage) -> Bool) -> [String: BrewPackage] {
        let outdated = outdatedPackages
        return LinkedUpgrades.waiting(among: outdated, staying: Set(outdated.filter { $0.kind == .formula && stays($0) }.map(\.id)))
    }

    /// Les formules que cette mise à jour laisse de côté pour n'en casser aucune.
    func held(by selection: UpgradeSelection) -> [String: BrewPackage] {
        switch selection {
        case .ids(let ids):
            let broken = breakages(updating: ids)
            guard !broken.isEmpty else { return [:] }
            return LinkedUpgrades.waiting(among: outdatedPackages, staying: Set(broken.map(\.formula.id)))
        case .idsAnyway: return [:]
        case .idsExceptInUse(let ids): return held(whileStaying: { !ids.contains($0.id) && self.isExcluded($0) || $0.pinned || $0.inUse })
        case .all: return heldByExcluded
        case .allExceptInUse: return heldPackages
        case .automatic:
            let ready = Set(autoReadyPackages.map(\.id))
            return held(whileStaying: { !ready.contains($0.id) })
        }
    }

    /// Ces paquets en retard, avec les formules à mettre à jour en même temps. On ne laisse pas brew s'en charger :
    /// il ne met pas à jour ce qui dépend d'une formule comme icu4c@79, dont le nom porte la version.
    private func withCompanions(_ ids: Set<String>) -> [BrewPackage] {
        let outdated = outdatedPackages.filter { !$0.pinned }
        let chosen = Set(outdated.filter { ids.contains($0.id) }.map(\.id))
        let all = chosen.union(LinkedUpgrades.companions(of: chosen, among: outdated))
        return outdated.filter { all.contains($0.id) }
    }

    /// Les formules épinglées que la mise à jour de ces paquets risque de casser.
    func breakages(updating ids: Set<String>) -> [LinkedUpgrades.Breakage] {
        let outdated = outdatedPackages
        return LinkedUpgrades.breakages(of: Set(outdated.filter(\.pinned).map(\.id)),
                                        updating: Set(withCompanions(ids).map(\.id)), among: outdated)
    }

    /// Les formules mises à jour en même temps que ces paquets, parce qu'elles risqueraient sinon de ne plus démarrer.
    func rescued(updating ids: Set<String>) -> [LinkedUpgrades.Breakage] {
        let all = Set(withCompanions(ids).map(\.id))
        return LinkedUpgrades.breakages(of: all.subtracting(ids), updating: all, among: outdatedPackages)
    }

    /// « Pas mis à jour, pour ne pas casser node, qui garde sa version pour l'instant : simdjson », une phrase par formule.
    func heldDescriptions(_ held: [String: BrewPackage], among ids: Set<String>? = nil) -> [String] {
        let concerned = outdatedPackages.filter { held[$0.id] != nil && ids?.contains($0.id) != false }
        return Dictionary(grouping: concerned) { held[$0.id]!.title }.sorted { $0.key < $1.key }.map { cause, list in
            tr("Pas mis à jour, pour ne pas casser %@, qui garde sa version pour l'instant : %@", cause,
               list.map(\.title).joined(separator: ", "))
        }
    }
    /// Info-bulle d'une formule qui attend.
    static func heldHelp(_ cause: BrewPackage) -> String {
        tr("Sera mis à jour en même temps que %@, qui risquerait sinon de ne plus démarrer", cause.title)
    }
    /// « 2 formules attendent… », ou nil si aucune n'attend.
    var heldSummary: String? {
        let count = heldPackages.count
        return count == 0 ? nil : trn(count, "%d formule attend une autre, qui ne peut pas être mise à jour pour l'instant.",
                                      "%d formules en attendent une autre, qui ne peut pas être mise à jour pour l'instant.")
    }

    /// Paquets en échec qui attendent encore leur mise à jour.
    var failedPackages: [BrewPackage] {
        guard let upgradeFailure else { return [] }
        // Une app en attente peut avoir échoué après « Mettre à jour maintenant ».
        return wantedPackages.filter { upgradeFailure.versions[$0.id] == $0.latestVersion }
    }

    /// Ce que la mise à jour automatique peut traiter sans risque : rien d'utilisé, rien qui a échoué récemment,
    /// et rien qui demande le mot de passe administrateur, sauf s'il a été donné il y a moins de 15 minutes.
    var autoEligiblePackages: [BrewPackage] {
        let held = held(by: .automatic)
        return autoReadyPackages.filter { held[$0.id] == nil }
    }

    /// Les mêmes, avant d'écarter les formules qui en casseraient une autre.
    private var autoReadyPackages: [BrewPackage] {
        let now = Date()
        let hasPassword = AdminPasswordCache.shared.current != nil
        return pendingPackages.filter { p in
            guard !p.inUse, !p.needsAdmin || hasPassword else { return false }
            guard !isSelf(p) else { return false }   // Brasseur lui-même : voir selfUpdateCandidate
            if let retry = autoRetryAt[p.id], now < retry { return false }
            return true
        }
    }
    var isBusy: Bool { currentTask != nil || !pendingTasks.isEmpty }

    func isIgnored(_ p: BrewPackage) -> Bool { ignored.contains(p.id) }
    func installedPackage(_ kind: PackageKind, _ name: String) -> BrewPackage? {
        packages.first { $0.kind == kind && $0.isNamed(name) }
    }

    func isInstalled(_ kind: PackageKind, _ name: String) -> Bool {
        packages.contains { $0.kind == kind && $0.isNamed(name) }
    }

    /// Paquets installés qui ont besoin de celui-ci (voir `BrewPackage.dependents`).
    func dependents(of package: BrewPackage) -> [BrewPackage] {
        BrewPackage.dependents(of: package, among: packages)
    }

    /// Apps proposées dans « À confier ».
    var handoverApps: [HandoverApp] { handoverFound.filter { handoverIgnored[$0.bundleID] == nil } }
    /// Séparé d'AppModel : la barre des menus n'a pas à se redessiner à chaque étape d'une mise à jour.
    private func publishHasHandover() {
        let has = !handoverApps.isEmpty
        if WindowState.shared.hasHandover != has { WindowState.shared.hasHandover = has }
    }
    func isActiveOrQueued(_ id: String) -> Bool { activeIDs.contains(id) || queuedIDs.contains(id) }
    /// Il reste des apps à confier, mais la personne ne veut plus qu'on les propose.
    var handoverAllIgnored: Bool { !handoverFound.isEmpty && handoverApps.isEmpty }

    // MARK: Démarrage et planification

    func start() {
        guard !started else { return }
        started = true
        observeWindows()
        applyDockPolicy()
        guard runner != nil else {
            loadError = tr("Homebrew n'est pas installé sur ce Mac (ni dans /opt/homebrew, ni dans /usr/local). Installez-le depuis brew.sh, puis relancez Brasseur.")
            return
        }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(online: online) }
        }
        monitor.start(queue: DispatchQueue(label: "brasseur.network"))
        pathMonitor = monitor

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(15))   // laisser le réseau revenir après la veille
                self?.scheduleTick()
            }
        })
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshUsage() }
            })
        }

        // Tolérance large : macOS regroupe ces réveils avec d'autres, moins de sorties de veille du processeur.
        let tick = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleTick()
                self?.maybeAutoCleanup()
                await self?.releaseTick()
                self?.maybeDownloadAhead()
            }
        }
        tick.tolerance = 20
        let usage = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshUsage() }
        }
        usage.tolerance = 5
        timers += [tick, usage]

        reportSelfUpdate()
        Task.detached(priority: .background) { AppBackup.removeLeftovers() }
        // Chargement immédiat depuis l'état local de brew, puis vérification réseau si elle est due.
        enqueue(tr("Lecture des paquets installés")) { await self.reload() }
        scheduleTick()
        #if TOURNAGE
        lastCheck = Date().addingTimeInterval(-35 * 60)
        Tournage.shared.lancer(self)
        #endif
    }

    private func networkChanged(online: Bool) {
        guard online != isOnline else { return }
        let cameBack = online && !isOnline
        isOnline = online
        appendLog(online ? .info : .error, online ? tr("Connexion réseau rétablie.")
                  : tr("Pas de connexion réseau : les vérifications reprendront à son retour."))
        if cameBack {
            Task {
                try? await Task.sleep(for: .seconds(5))
                self.scheduleTick()
            }
        }
    }

    /// Lance `brew update` quand c'est dû : intervalle normal, ou 15 min après un échec.
    func scheduleTick() {
        if appleTools != nil, AppleTools.installedDates() != appleToolsDates { appleTools = nil }
        guard autoCheck, runner != nil, isOnline, !checkQueued else { return }
        let due: Date
        if lastAttemptFailed, let lastAttempt {
            due = lastAttempt.addingTimeInterval(15 * 60)
        } else {
            due = (lastCheck ?? .distantPast).addingTimeInterval(checkInterval.interval)
        }
        if Date() >= due { checkForUpdates(automatic: true) }
        maybeAutoUpgrade()
    }

    /// brew cleanup tous les 7 jours, en tâche de fond, quand rien d'autre ne tourne.
    func maybeAutoCleanup() {
        guard runner != nil, loaded, !isBusy else { return }
        if let last = defaults.object(forKey: Keys.lastCleanup) as? Date,
           Date().timeIntervalSince(last) < 7 * 24 * 3600 { return }
        // Noté avant de lancer : un échec n'est retenté que la semaine suivante.
        defaults.set(Date(), forKey: Keys.lastCleanup)
        cleanup(automatic: true)
    }

    /// Les formules qui tournent, et leurs dépendances, gardent leur ancienne version sur disque
    /// (upgrade et cleanup ne les suppriment pas).
    private func inUseCleanupProtection() -> [String: String] {
        let running = packages.filter { $0.kind == .formula && $0.inUse }
        let protected = Set(running.map(\.name) + running.flatMap(\.runtimeDeps))
        return protected.isEmpty ? [:] : ["HOMEBREW_NO_CLEANUP_FORMULAE": protected.sorted().joined(separator: ",")]
    }

    /// Spotlight bloqué (souvent un partage réseau injoignable) : brew a été débloqué, on prévient
    /// une fois par heure au plus.
    func spotlightStalled() {
        if let lastSpotlightWarning, Date().timeIntervalSince(lastSpotlightWarning) < 3600 { return }
        lastSpotlightWarning = Date()
        let mounts = ProcessScanner.networkMounts()
        let message = mounts.isEmpty
            ? tr("Spotlight ne répond pas : brew a continué sans l'attendre.")
            : tr("Spotlight ne répond pas, sans doute à cause d'un partage réseau injoignable (%@) : brew a continué sans l'attendre. Démontez le partage bloqué pour que Spotlight et le Finder répondent à nouveau.", mounts.joined(separator: ", "))
        fail(message)
    }

    /// Lance la mise à jour automatique quand la file est libre et qu'il y a de quoi faire.
    func maybeAutoUpgrade() {
        #if TOURNAGE
        if true { return }
        #endif
        guard autoUpgrade, usageKnown, runner != nil, loaded, isOnline, !isBusy else { return }
        if let lastAutoRun, Date().timeIntervalSince(lastAutoRun) < 120 { return }
        // Brasseur ne se met à jour que quand il n'y a plus rien d'autre à faire.
        let selfUpdate = autoEligiblePackages.isEmpty ? selfUpdateCandidate : nil
        guard !autoEligiblePackages.isEmpty || selfUpdate != nil else { return }
        // Le Mac se rendormirait en plein téléchargement : on attend qu'il soit vraiment allumé.
        guard SystemPower.isFullyAwake else {
            if !deferredWhileAsleep {
                deferredWhileAsleep = true
                appendLog(.info, tr("Le Mac est en veille : la mise à jour automatique attendra son réveil."))
            }
            return
        }
        deferredWhileAsleep = false
        lastAutoRun = Date()
        if let selfUpdate { startSelfUpdate(selfUpdate, automatic: true) } else { upgrade(.automatic) }
    }

    // MARK: Téléchargement en avance

    /// Télécharge la prochaine mise à jour sans l'installer (`brew fetch`), une à la fois, en tâche de fond.
    /// Jamais pendant une autre opération brew qu'une mise à jour : `brew update` change les casks que fetch lit,
    /// et `brew cleanup` efface des fichiers du cache.
    func maybeDownloadAhead() {
        #if TOURNAGE
        if true { return }
        #endif
        guard downloadAhead, aheadTask == nil, let runner, loaded, isOnline else { return }
        guard currentTask == nil ? pendingTasks.isEmpty : queueAllowsAhead else { return }
        let now = Date()
        if let aheadPausedUntil, now < aheadPausedUntil { return }
        guard SystemPower.isFullyAwake,
              let p = DownloadAhead.next(among: wantedPackages, waits: waits, downloaded: downloadedAhead,
                                         retryAt: aheadRetryAt, installing: installingIDs, upcoming: upcomingIDs, now: now)
        else { return }
        let handle = BrewRunner.RunHandle()
        aheadID = p.id
        aheadHandle = handle
        aheadTask = Task { @MainActor in
            // brew ne dit plus « Already downloaded » : on regarde avant si le fichier est déjà là.
            let cache = await runner.run(["--cache", p.kind.flag, p.name], timeout: 60, priority: .background)
            let path = cache.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
            let wasThere = cache.ok && !path.isEmpty && FileManager.default.fileExists(atPath: path)
            // --retry : un fichier déjà en cache dont la somme de contrôle ne correspond plus est téléchargé à nouveau.
            let r = await runner.run(["fetch", p.kind.flag, "--retry", p.name], cancellable: true,
                                     priority: .background, handle: handle)
            self.aheadTask = nil
            self.aheadID = nil
            self.aheadHandle = nil
            // Arrêté pour laisser passer une autre opération : repris plus tard, brew continue le fichier entamé.
            guard !handle.isStopped, !r.cancelled else { return }
            if r.ok {
                self.downloadedAhead[p.id] = p.latestVersion
                if !wasThere {
                    self.appendLog(.info, tr("%@ %@ est téléchargé, prêt à installer.", p.title, p.shortVersions.latest))
                }
            } else {
                // Rien de grave : l'installation téléchargera elle-même le fichier.
                self.aheadRetryAt[p.id] = Date().addingTimeInterval(r.downloadWasCut ? 15 * 60 : 6 * 3600)
                self.appendLog(.info, tr("Le téléchargement en avance de %@ a échoué : %@", p.title, r.failureSummary))
            }
            self.maybeDownloadAhead()
        }
    }

    /// Arrête le téléchargement en avance en cours et attend qu'il soit fini.
    private func stopDownloadAhead() async {
        aheadHandle?.stop()
        await aheadTask?.value
    }

    /// Avant que brew installe ces paquets : il refuse un fichier en cours de téléchargement dans un autre
    /// processus, on attend donc la fin de ce téléchargement. Le paquet suivant se télécharge pendant l'installation.
    private func beginInstalling(_ list: [BrewPackage]) async {
        let ids = list.map(\.id)
        installingIDs = Set(ids)
        upcomingIDs.removeAll { ids.contains($0) }
        if let aheadID, ids.contains(aheadID), let p = list.first(where: { $0.id == aheadID }) {
            appendLog(.info, tr("%@ finit de se télécharger…", p.title))
            await aheadTask?.value
        }
        maybeDownloadAhead()
    }

    // MARK: Mise à jour de Brasseur lui-même

    /// Chemin réel de cette copie de Brasseur.
    private static let ownAppPath = Bundle.main.bundleURL.resolvingSymlinksInPath().path

    /// Le cask de Brasseur, quand c'est cette copie-ci qu'il a installée.
    func isSelf(_ p: BrewPackage) -> Bool {
        p.kind == .cask && p.appPaths.contains { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path == Self.ownAppPath }
    }

    /// Sortie de brew pendant que Brasseur était fermé pour se mettre à jour.
    private static var selfUpdateLog: URL? { AskpassSession.baseDirectory?.appendingPathComponent("self-update.log") }

    /// Brasseur peut se mettre à jour seul : aucune fenêtre ouverte, pas d'échec dans les 6 dernières heures.
    private var selfUpdateCandidate: BrewPackage? {
        guard let p = pendingPackages.first(where: isSelf) else { return nil }
        if let last = defaults.object(forKey: Keys.selfUpdateAttempt) as? Date,
           Date().timeIntervalSince(last) < 6 * 3600 { return nil }
        let windowOpen = NSApp.windows.contains { $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }
        return windowOpen ? nil : p
    }

    /// Ferme Brasseur, le met à jour avec brew, puis le relance (voir BrewRunner.launchSelfUpgrade).
    func startSelfUpdate(_ p: BrewPackage, automatic: Bool = false) {
        enqueue(tr("Mise à jour de Brasseur")) {
            guard let runner = self.runner, let log = Self.selfUpdateLog else { return }
            if automatic, self.releaseDelay != .none {
                guard await self.reload(priority: .background), self.pendingPackages.contains(where: self.isSelf) else { return }
            }
            try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Noté avant : en cas d'échec, pas de nouvel essai avant 6 h, même après la relance.
            self.defaults.set(Date(), forKey: Keys.selfUpdateAttempt)
            do {
                try runner.launchSelfUpgrade(cask: p.name, appPath: Self.ownAppPath, log: log)
            } catch {
                self.appendLog(.error, tr("Brasseur n'a pas pu se mettre à jour : %@", error.localizedDescription))
                return
            }
            self.appendLog(.info, tr("Brasseur se ferme pour se mettre à jour, puis se relance."))
            NSApp.terminate(nil)
        }
    }

    /// Au lancement : résultat de la mise à jour faite pendant que Brasseur était fermé.
    private func reportSelfUpdate() {
        guard let log = Self.selfUpdateLog, let text = try? String(contentsOf: log, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: log)
        let result = CommandResult(status: text.contains("status=0") ? 0 : 1, stdout: Data(text.utf8), stderr: "",
                                   timedOut: false, cancelled: false)
        if succeeded(result) {
            defaults.removeObject(forKey: Keys.selfUpdateAttempt)
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            appendLog(.success, tr("Brasseur a été mis à jour en version %@.", version))
        } else {
            let lines = text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("status=") }
            let reason = lines.last(where: { $0.hasPrefix("Error") }) ?? lines.last ?? "?"
            appendLog(.error, tr("La mise à jour de Brasseur a échoué : %@. Nouvel essai dans 6 heures.", reason))
        }
    }

    func checkForUpdates(automatic: Bool = false) {
        #if TOURNAGE
        if automatic { return }
        #endif
        guard !checkQueued else { return }
        checkQueued = true
        enqueue(Self.checkLabel) {
            await self.performCheck(automatic: automatic)
            self.checkQueued = false
        }
    }

    private func performCheck(automatic: Bool) async {
        guard let runner else { return }
        lastAttempt = Date()
        if !isOnline {
            lastAttemptFailed = true
            lastCheckError = tr("Hors ligne")
            appendLog(.error, tr("Pas de connexion réseau : vérification reportée."))
        } else {
            let result = await runner.run(["update"], timeout: 300, cancellable: true,
                                         priority: automatic ? .background : .utility, onLine: logSink)
            if succeeded(result) {
                lastAttemptFailed = false
                lastCheckError = nil
                lastCheck = Date()
                defaults.set(lastCheck, forKey: Keys.lastCheck)
            } else {
                lastAttemptFailed = true
                lastCheckError = result.failureSummary
                appendLog(.error, tr("La vérification (brew update) a échoué : %@. Nouvel essai dans 15 minutes.", result.failureSummary))
            }
        }
        await reload(priority: automatic ? .background : .utility)
        Task {
            await refreshReleaseDates()
            announcePending(notify: automatic)
            maybeAutoUpgrade()
            maybeDownloadAhead()
        }
    }

    /// brew a fait ce qu'on lui demandait, même s'il finit en erreur pour n'avoir pas pu recompiler pkgconf.
    private func succeeded(_ r: CommandResult) -> Bool {
        if r.ok { return true }
        let tools = r.cancelled ? nil : AppleTools(output: r.stdoutString + "\n" + r.stderr)
        if let tools {
            appleToolsDates = AppleTools.installedDates()
            appleTools = tools
        }
        guard r.onlyPkgconfFailed else { return false }
        appendLog(.info, tools == nil
            ? tr("L'opération a réussi. Homebrew n'a seulement pas pu recompiler pkgconf pour cette version de macOS.")
            : tr("L'opération a réussi. Homebrew n'a seulement pas pu recompiler pkgconf : les outils de développement d'Apple sont à mettre à jour."))
        return true
    }

    /// Prévient des mises à jour à faire dont on n'a pas encore parlé : trouvées à l'instant, ou dont l'attente se termine.
    private func announcePending(notify wanted: Bool = true) {
        let fresh = pendingPackages.filter { announced?.contains($0.id) == false }
        if wanted, notifyNewUpdates, !fresh.isEmpty { notify(fresh) }
        announced = Set(pendingPackages.map(\.id))
    }

    // MARK: Délai avant la mise à jour des apps

    /// Recalcule les attentes à partir des dates déjà connues.
    /// - Parameter checked: la recherche de mises à jour dont les paquets viennent d'être lus.
    private func updateWaits(checked: Date? = nil) {
        let now = Date()
        // Sans délai, rien n'est suivi ni demandé.
        if releaseDelay == .none {
            releases = ReleaseRecords()
        } else {
            releases.track(wantedPackages.filter { $0.kind == .cask }, checked: checked, complete: outdatedKnown, now: now)
        }
        let next = releases.waits(delay: releaseDelay, now: now)
        if next != waits { waits = next }
    }

    /// Demande les dates de sortie qui manquent, puis note les attentes au journal. Hors de la file de brew :
    /// en attendant les dates, les apps attendent depuis leur détection.
    private func refreshReleaseDates() async {
        if let releaseTask { return await releaseTask.value }
        let task = Task { @MainActor in
            defer { releaseTask = nil }
            await fetchReleaseDates()
            logWaits()
        }
        releaseTask = task
        await task.value
    }

    /// Une demande par version, une app après l'autre, et seulement si l'app attend : sinon, sa date ne changerait rien.
    private func fetchReleaseDates() async {
        let missing = waitingPackages.filter {
            releases[$0.id]?.published == nil && Date() >= releaseRetryAt[$0.id] ?? .distantPast
        }
        guard let runner, isOnline, !missing.isEmpty else { return }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var found: [(cask: BrewPackage, history: ReleaseHistory)] = []
        let retry = Date().addingTimeInterval(15 * 60)
        for (index, cask) in missing.enumerated() {
            do {
                if let history = try await ReleaseDates.history(of: cask, prefix: runner.prefix, session: session) {
                    found.append((cask, history))
                } else {
                    releaseRetryAt[cask.id] = retry
                }
            } catch {
                // Les dates des taps tiers sont déjà sur le Mac.
                let offline = missing[index...].filter { $0.tap == "homebrew/cask" }
                for cask in offline { releaseRetryAt[cask.id] = retry }
                break
            }
        }
        var records = releases
        for item in found { records.read(item.history, for: item.cask) }
        releases = records
        updateWaits()
    }

    /// Chaque minute : le temps restant diminue, des attentes se terminent.
    private func releaseTick() async {
        guard !waits.isEmpty else { return }
        updateWaits()
        await refreshReleaseDates()
        announcePending()
        maybeAutoUpgrade()
    }

    /// Dit au journal quelles apps attendent et jusqu'à quand, une fois par date.
    private func logWaits() {
        let fresh = waitingPackages.filter { loggedWaits[$0.id] != waits[$0.id]?.end }
        if !fresh.isEmpty { appendLog(.info, waitsDescription(fresh)) }
        loggedWaits = waits.mapValues(\.end)
    }

    private func waitsDescription(_ list: [BrewPackage]) -> String {
        tr("Pas encore mis à jour, car leur version est récente : %@", list.compactMap { p in
            waits[p.id].map { tr("%@ %@ (attend jusqu'au %@)", p.title, p.shortVersions.latest, exactDate($0.end)) }
        }.joined(separator: ", "))
    }

    // MARK: Chargement

    /// - Returns: false si la liste n'a pas pu être lue : celle d'avant est gardée.
    @discardableResult
    func reload(priority: BrewRunner.Priority = .utility) async -> Bool {
        guard let runner else { return false }
        let checked = lastCheck
        async let info = runner.run(["info", "--json=v2", "--installed"], timeout: 180, priority: priority)
        async let outdated = runner.run(["outdated", "--json=v2", "--greedy"], timeout: 180, priority: priority)
        async let services = runner.run(["services", "list", "--json"], timeout: 60, priority: priority)
        let (i, o, s) = await (info, outdated, services)
        guard i.ok else {
            loadError = tr("Brasseur n'arrive pas à lire la liste des paquets installés : %@", i.failureSummary)
            appendLog(.error, loadError!)
            return false
        }
        let infoData = i.stdout
        let outdatedData = o.ok || !o.stdout.isEmpty ? o.stdout : nil
        let servicesData = s.ok ? s.stdout : nil
        let parsed = await Task.detached {
            Result { try BrewParser.packages(info: infoData, outdated: outdatedData, services: servicesData) }
        }.value
        switch parsed {
        case .success(var list):
            let usage = readUsage(of: list, prefix: runner.prefix)
            let previous = Dictionary(packages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for idx in list.indices {
                if let usage {
                    list[idx].apply(usage[list[idx].id])
                } else if let old = previous[list[idx].id] {
                    list[idx].runningProcesses = old.runningProcesses
                    list[idx].runningExtensions = old.runningExtensions
                }
                if learnedAdmin.contains(list[idx].id) { list[idx].needsAdmin = true }
                // Taille déjà connue pour la même version : on la garde.
                if let old = previous[list[idx].id], old.installedVersion == list[idx].installedVersion {
                    list[idx].size = old.size
                }
            }
            #if TOURNAGE
            Tournage.shared.retouche(&list)
            #endif
            packages = list
            computeMissingSizes()
            loaded = true
            loadError = nil
            outdatedKnown = BrewParser.canRead(outdated: outdatedData)
            updateWaits(checked: checked)
            let pending = Set(pendingPackages.map(\.id))
            announced = announced?.intersection(pending) ?? pending
            refreshHandover()
            // Après une mise à jour, un service a pu redémarrer : sa ligne et ses ports sont relus.
            ServicesModel.shared.refresh(force: true, priority: priority)
            return true
        case .failure(let error):
            loadError = tr("brew a répondu dans un format que Brasseur ne comprend pas : %@", error.localizedDescription)
            appendLog(.error, loadError!)
            return false
        }
    }

    // MARK: Tailles sur disque

    private var sizeTask: Task<Void, Never>?

    /// Calcule en arrière-plan les tailles manquantes et les publie par petits lots.
    private func computeMissingSizes() {
        guard let runner else { return }
        let cellar = runner.prefix + "/Cellar/"
        let caskroom = runner.prefix + "/Caskroom/"
        let todo: [(String, [String])] = packages.filter { $0.size == nil }.compactMap { p in
            // Formule : tout son dossier Cellar. Cask : ses .app, sinon son dossier Caskroom (outils en ligne de commande).
            let paths = p.kind == .formula ? [cellar + p.name] : (p.appPaths.isEmpty ? [caskroom + p.name] : p.appPaths)
            return paths.isEmpty ? nil : (p.id, paths)
        }
        guard !todo.isEmpty else { return }
        sizeTask?.cancel()
        sizeTask = Task.detached(priority: .background) {
            var batch: [String: Int64] = [:]
            for (id, paths) in todo {
                if Task.isCancelled { return }
                batch[id] = paths.reduce(0) { $0 + Self.diskSize($1) }
                if batch.count >= 15 {
                    let done = batch; batch = [:]
                    await MainActor.run { AppModel.shared.applySizes(done) }
                }
            }
            let done = batch
            await MainActor.run { AppModel.shared.applySizes(done) }
        }
    }

    private func applySizes(_ sizes: [String: Int64]) {
        guard !sizes.isEmpty else { return }
        var list = packages
        for idx in list.indices { if let s = sizes[list[idx].id] { list[idx].size = s } }
        packages = list
    }

    nonisolated static func diskSize(_ path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys),
                                                              options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }

    /// État des services relu par ServicesModel (après un démarrage ou un arrêt depuis Brasseur) :
    /// un service qui tourne protège sa formule des mises à jour. Les services système sont laissés tels que
    /// brew les voit (sans sudo, il les croit arrêtés), pour ne pas changer d'avis à chaque lecture.
    func applyServiceStatus(_ services: [BrewService]) {
        var list = packages
        var changed = false
        for s in services where !s.system {
            guard let idx = list.firstIndex(where: { $0.kind == .formula && $0.name == s.name }) else { continue }
            if list[idx].serviceStatus != s.brewStatus || list[idx].serviceUser != s.owner {
                list[idx].serviceStatus = s.brewStatus
                list[idx].serviceUser = s.owner
                changed = true
            }
        }
        if changed { packages = list }
    }

    /// Ce qui tourne en ce moment, ou nil si macOS ne le dit plus : dit une fois, et l'automatique s'arrête.
    private func readUsage(of list: [BrewPackage], prefix: String) -> [String: ProcessScanner.Usage]? {
        let usage = ProcessScanner.usage(for: list, prefix: prefix)
        if usage == nil, usageKnown {
            let problem = tr("Brasseur n'arrive pas à voir quelles apps sont ouvertes sur cette version de macOS.")
            fail(autoUpgrade ? problem + " " + tr("La mise à jour automatique est en pause, pour ne pas toucher à une app que vous utilisez.") : problem)
        }
        usageKnown = usage != nil
        return usage
    }

    func refreshUsage() {
        let found = markOpen(handoverFound)
        if found != handoverFound { handoverFound = found }
        #if TOURNAGE
        if true { return }   // l'utilisation des paquets est fixée par le tournage
        #endif
        guard let runner, !packages.isEmpty, let usage = readUsage(of: packages, prefix: runner.prefix) else { return }
        var changed = false
        var list = packages
        for idx in list.indices {
            if list[idx].apply(usage[list[idx].id]) { changed = true }
        }
        if changed { packages = list }
    }

    // MARK: Mises à jour

    enum UpgradeSelection {
        /// Ces paquets-là, et ce qu'ils casseraient. Ceux qui casseraient une formule épinglée sont laissés de côté.
        case ids(Set<String>)
        /// Les mêmes, y compris ceux-là : la personne a été prévenue et l'a accepté.
        case idsAnyway(Set<String>)
        /// Ces paquets-là, sauf ceux qui sont utilisés au moment de la mise à jour.
        case idsExceptInUse(Set<String>)
        case all
        case allExceptInUse
        case automatic

        /// Choisis par Brasseur et non par la personne : les apps qui attendent la fin du délai n'y sont pas.
        var isBulk: Bool {
            switch self {
            case .ids, .idsAnyway, .idsExceptInUse: return false
            case .all, .allExceptInUse, .automatic: return true
            }
        }
    }

    /// Ce que la mise à jour fait à un paquet utilisé.
    enum InUseEffect { case closesApp, restartsService, replacedWhileRunning }

    /// Effet de la mise à jour sur un paquet utilisé, ou nil si elle ne dérange rien : paquet non utilisé,
    /// Brasseur lui-même (il se relance seul), ou app ouverte laissée de côté (option « fermer et relancer » coupée).
    /// Suit les mêmes règles que performUpgrade.
    func inUseEffect(_ p: BrewPackage) -> InUseEffect? {
        guard p.inUse, !isSelf(p) else { return nil }
        if p.kind == .cask, !runningApps(for: p).isEmpty { return quitAndRelaunch ? .closesApp : nil }
        if p.kind == .formula, p.serviceRunning, restartServices, (p.serviceUser ?? NSUserName()) == NSUserName() {
            return .restartsService
        }
        return .replacedWhileRunning
    }

    /// Paquets utilisés que cette mise à jour dérangerait, d'après l'état actuel des processus,
    /// et la même mise à jour sans les paquets utilisés.
    func inUseImpact(of selection: UpgradeSelection) -> (total: Int, affected: [BrewPackage], safe: UpgradeSelection, safeCount: Int) {
        refreshUsage()
        let list = resolve(selection)
        let safe: UpgradeSelection
        switch selection {
        case .ids(let ids), .idsAnyway(let ids), .idsExceptInUse(let ids): safe = .idsExceptInUse(ids)
        case .all, .allExceptInUse: safe = .allExceptInUse
        case .automatic: safe = .automatic
        }
        return (list.count, list.filter { inUseEffect($0) != nil }, safe, resolve(safe).count)
    }

    /// - Parameter approvedInUse: paquets utilisés que la personne a accepté de déranger dans la confirmation
    ///   (app fermée puis relancée, service redémarré). Aucun autre paquet utilisé ne sera dérangé.
    func upgrade(_ selection: UpgradeSelection, approvedInUse: Set<String> = [], label: String? = nil) {
        Task { @MainActor in await self.requestUpgrade(selection, approvedInUse: approvedInUse, label: label) }
    }

    /// Demande le mot de passe tout de suite si des apps « admin » sont concernées, puis met en file.
    /// Faux si rien n'a été mis en file (annulé, ou rien à mettre à jour).
    @discardableResult
    func requestUpgrade(_ selection: UpgradeSelection, approvedInUse: Set<String>, label: String?) async -> Bool {
        var excluded = Set<String>()
        var adminPassword: String?
        if case .automatic = selection {} else {
            let list = resolve(selection)
            let admins = list.filter { $0.kind == .cask && $0.needsAdmin }
            if !admins.isEmpty {
                switch await AdminPasswordPrompt.ask(operations: admins.map { Self.upgradeDescription($0) },
                                                     allowSkip: admins.count < list.count) {
                case .password(let secret): adminPassword = secret
                case .skip: excluded = Set(admins.map(\.id))
                case .cancel: return false
                }
            }
        }
        let title: String
        switch selection {
        case .ids(let ids), .idsAnyway(let ids):
            let names = packages.filter { ids.contains($0.id) }.map(\.title)
            title = label ?? (names.count == 1 ? tr("Mise à jour de %@", names[0]) : tr("Mise à jour de %d paquets", names.count))
        case .idsExceptInUse:
            let names = resolve(selection).map(\.title)
            title = label ?? (names.count == 1 ? tr("Mise à jour de %@", names[0]) : tr("Mise à jour de %d paquets", names.count))
        case .all: title = label ?? tr("Mise à jour de tous les paquets")
        case .allExceptInUse: title = label ?? tr("Mise à jour des paquets non utilisés")
        case .automatic: title = label ?? tr("Mise à jour automatique des paquets non utilisés")
        }
        let expected = Set(resolve(selection).map(\.id)).subtracting(excluded)
        guard !expected.isEmpty else { return false }
        queuedIDs.formUnion(expected)
        enqueue(title, allowsAhead: true) {
            await self.performUpgrade(selection, expected: expected, excluded: excluded,
                                      approvedInUse: approvedInUse, adminPassword: adminPassword)
        }
        return true
    }

    private func resolve(_ selection: UpgradeSelection) -> [BrewPackage] {
        switch selection {
        case .ids(let ids):
            let held = held(by: selection)
            return withCompanions(ids.filter { held[$0] == nil })
        case .idsAnyway(let ids): return withCompanions(ids)
        case .idsExceptInUse(let ids):
            let held = held(by: selection)
            return withCompanions(Set(outdatedPackages.filter { ids.contains($0.id) && !$0.inUse && held[$0.id] == nil }.map(\.id)))
        case .all: return pendingPackages
        case .allExceptInUse: return freePackages
        case .automatic: return usageKnown ? autoEligiblePackages : []
        }
    }

    private func performUpgrade(_ selection: UpgradeSelection, expected: Set<String>, excluded: Set<String> = [],
                                approvedInUse: Set<String> = [], adminPassword: String? = nil) async {
        queuedIDs.subtract(expected)
        guard let runner else { return }
        guard isOnline else {
            if case .automatic = selection { return }
            fail(tr("Pas de connexion réseau : impossible de télécharger les mises à jour."))
            return
        }
        // brew installe la version qu'il connaît à cet instant : un `brew update` lancé dans un terminal a pu en
        // apporter une plus récente, qui doit attendre à son tour.
        if selection.isBulk, releaseDelay != .none, resolve(selection).contains(where: { $0.kind == .cask }) {
            guard await reload() else { return }
        }
        refreshUsage()
        var list = resolve(selection).filter { !excluded.contains($0.id) }
        // L'accord vaut pour ce que la confirmation a montré : un paquet utilisé depuis (app ouverte pendant
        // l'attente dans la file, par exemple) n'est ni fermé ni redémarré sans nouvelle question.
        let usedSince = list.filter { inUseEffect($0) != nil && !approvedInUse.contains($0.id) }
        if !usedSince.isEmpty {
            appendLog(.info, tr("Pas mis à jour, car utilisés depuis que vous avez lancé la mise à jour : %@",
                                usedSince.map(\.title).joined(separator: ", ")))
            let ids = Set(usedSince.map(\.id))
            list.removeAll { ids.contains($0.id) }
            // Et ce qui les casserait attend avec eux.
            let linked = LinkedUpgrades.waiting(among: outdatedPackages, staying: ids)
            for text in heldDescriptions(linked, among: Set(list.map(\.id))) { appendLog(.info, text) }
            list.removeAll { linked[$0.id] != nil }
        }
        let isAutomatic: Bool
        if case .automatic = selection { isAutomatic = true } else { isAutomatic = false }
        // Mot de passe donné il y a moins de 15 minutes : la mise à jour automatique s'en sert, sans jamais ouvrir de fenêtre.
        let autoPassword = isAutomatic ? AdminPasswordCache.shared.current : nil
        let autoPolicy: BrewRunner.PasswordPolicy = autoPassword.map { .provided($0) } ?? .denied
        let protectInUse: Bool
        switch selection {
        case .allExceptInUse, .automatic, .idsExceptInUse: protectInUse = true
        default: protectInUse = false
        }
        if protectInUse {
            let skipped: [BrewPackage]
            if case .idsExceptInUse(let ids) = selection {
                skipped = outdatedPackages.filter { ids.contains($0.id) && $0.inUse }
            } else {
                skipped = pendingPackages.filter(\.inUse)
            }
            if !skipped.isEmpty {
                appendLog(.info, tr("Pas mis à jour, car utilisés en ce moment : %@", skipped.map(\.title).joined(separator: ", ")))
            }
        }
        var named: Set<String>?
        if case .idsExceptInUse(let ids) = selection { named = ids } else if case .ids(let ids) = selection { named = ids }
        for text in heldDescriptions(held(by: selection), among: named) { appendLog(.info, text) }
        if isAutomatic, autoPassword == nil {
            let admin = pendingPackages.filter { $0.needsAdmin && !$0.inUse }
            if !admin.isEmpty {
                appendLog(.info, tr("Pas mis à jour automatiquement, car ils demandent le mot de passe administrateur : %@",
                                   admin.map(\.title).joined(separator: ", ")))
            }
        }
        if selection.isBulk {
            // La mise à jour automatique les a déjà notées quand leur attente a commencé.
            if !isAutomatic, !waitingPackages.isEmpty { appendLog(.info, waitsDescription(waitingPackages)) }
            let overdue = list.filter { releases.isCutShort($0.id, delay: releaseDelay, now: Date()) }
            if !overdue.isEmpty {
                appendLog(.info, tr("Mis à jour sans attendre davantage, car leurs versions se suivent de trop près depuis 7 jours : %@",
                                    overdue.map(\.title).joined(separator: ", ")))
            }
        }
        guard !list.isEmpty else {
            appendLog(.info, tr("Rien à mettre à jour."))
            return
        }
        activeIDs.formUnion(list.map(\.id))
        defer { activeIDs.subtract(list.map(\.id)) }
        // Brasseur lui-même n'y est pas : il se met à jour une fois fermé.
        progress = UpgradeProgress(list.filter { !isSelf($0) })
        defer { progress = nil }
        if let upgradeFailure, list.contains(where: { upgradeFailure.versions[$0.id] != nil }) { self.upgradeFailure = nil }

        let gen = generation
        var failures: [String] = []
        /// Échecs dus à une connexion coupée en plein téléchargement : nouvel essai plus tôt.
        var cutDownloads: Set<String> = []
        var formulae = list.filter { $0.kind == .formula }
        // Brasseur ne peut pas se remplacer pendant qu'il tourne : il se met à jour en dernier, une fois fermé.
        let selfPackage = list.first(where: isSelf)
        var casks = list.filter { $0.kind == .cask && !isSelf($0) }
        // Ordre des installations : les formules, puis les apps (sans la fenêtre du mot de passe : les « admin » d'abord).
        upcomingIDs = (formulae + (isAutomatic ? casks : casks.filter(\.needsAdmin) + casks.filter { !$0.needsAdmin })).map(\.id)
        defer { upcomingIDs = []; installingIDs = [] }

        // Fermer proprement les apps ouvertes pour les relancer après, plutôt que de laisser brew les tuer.
        var relaunch: [URL] = []
        for cask in casks where cask.inUse {
            let apps = runningApps(for: cask)
            guard !apps.isEmpty else { continue }
            if !quitAndRelaunch {
                appendLog(.info, tr("%@ est ouvert : il n'est pas mis à jour, car l'option « Fermer puis relancer les apps ouvertes » est décochée dans les réglages.", cask.title))
                casks.removeAll { $0.id == cask.id }
                progress?.finish([cask.id], ok: false)
                continue
            }
            appendLog(.info, tr("Fermeture de %@…", cask.title))
            if await quit(apps) {
                relaunch.append(contentsOf: apps.compactMap(\.bundleURL))
            } else {
                appendLog(.error, tr("%@ ne s'est pas fermé, peut-être parce qu'il attend une réponse dans une de ses fenêtres : il n'a pas été mis à jour.", cask.title))
                failures.append(cask.name)
                casks.removeAll { $0.id == cask.id }
                progress?.finish([cask.id], ok: false)
            }
        }

        if !formulae.isEmpty {
            var env = inUseCleanupProtection()
            // Ne pas embarquer des paquets utilisés via la mise à jour de leurs dépendances. Celles qui pourraient
            // les casser ne sont pas dans la liste (LinkedUpgrades).
            if protectInUse { env["HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK"] = "1" }
            await beginInstalling(formulae)
            let r = await runner.run(["upgrade", "--formula", "--yes"] + formulae.map(\.name),
                                     extraEnv: env, cancellable: true,
                                     password: isAutomatic ? autoPolicy : .prompt(operation: Self.upgradeDescription(formulae)),
                                     priority: isAutomatic ? .background : .utility,
                                     onLine: logSink)
            let ok = succeeded(r)
            progress?.finish(formulae.map(\.id), ok: ok)
            if !ok {
                failures.append(contentsOf: formulae.map(\.name))
                // Une seule commande pour toutes les formules : un téléchargement coupé les fait toutes échouer.
                if r.downloadWasCut { cutDownloads.formUnion(formulae.map(\.name)) }
                appendLog(.error, r.failureSummary)
            }
            if r.cancelled { formulae = [] }
        }
        if !casks.isEmpty, gen == generation {
            // --greedy : les apps qui se mettent à jour seules sont traitées comme les autres.
            let args = ["upgrade", "--cask", "--yes", "--greedy"]
            if isAutomatic {
                // Une par une et sans dialogue de mot de passe : sans mot de passe donné il y a moins de 15 minutes,
                // un cask qui réclame sudo échoue en silence et n'est plus proposé hors de ce créneau.
                for cask in casks where gen == generation {
                    if cask.needsAdmin, autoPassword == nil {
                        // Le créneau de 15 minutes s'est fermé depuis le choix des paquets.
                        appendLog(.info, tr("%@ n'a pas été mis à jour : il demande le mot de passe administrateur.", cask.title))
                        progress?.finish([cask.id], ok: false)
                        continue
                    }
                    await beginInstalling([cask])
                    let r = await runner.runRetryingBusyImage(args + [cask.name], cancellable: true, password: autoPolicy,
                                                              priority: .background, onLine: logSink)
                    let ok = succeeded(r)
                    progress?.finish([cask.id], ok: ok)
                    guard !ok else { continue }
                    failures.append(cask.name)
                    let text = (r.stderr + r.stdoutString).lowercased()
                    if r.downloadWasCut {
                        cutDownloads.insert(cask.name)
                        appendLog(.error, r.failureSummary)
                    } else if text.contains("sudo") || text.contains("password") || text.contains("askpass") {
                        learnedAdmin.insert(cask.id)
                        appendLog(.info, tr("%@ demande le mot de passe administrateur : il ne sera mis à jour automatiquement que dans les 15 minutes qui suivent sa saisie.", cask.title))
                    } else {
                        appendLog(.error, r.failureSummary)
                    }
                }
            } else {
                // Les apps « admin » avec le mot de passe saisi au moment du clic, une par une.
                for cask in casks where cask.needsAdmin && gen == generation {
                    guard let adminPassword else {
                        appendLog(.info, tr("%@ n'a pas été mis à jour : il demande le mot de passe administrateur.", cask.title))
                        failures.append(cask.name)
                        progress?.finish([cask.id], ok: false)
                        continue
                    }
                    await beginInstalling([cask])
                    let r = await runner.runRetryingBusyImage(args + [cask.name], cancellable: true,
                                                              password: .provided(adminPassword), onLine: logSink)
                    let ok = succeeded(r)
                    progress?.finish([cask.id], ok: ok)
                    if !ok { failures.append(cask.name); appendLog(.error, r.failureSummary) }
                }
                let others = casks.filter { !$0.needsAdmin }
                if !others.isEmpty, gen == generation {
                    await beginInstalling(others)
                    let r = await runner.runRetryingBusyImage(args + others.map(\.name), cancellable: true,
                                                              password: .prompt(operation: Self.upgradeDescription(others)),
                                                              onLine: logSink)
                    let ok = succeeded(r)
                    progress?.finish(others.map(\.id), ok: ok)
                    if !ok { failures.append(contentsOf: others.map(\.name)); appendLog(.error, r.failureSummary) }
                }
            }
        }

        await self.relaunch(relaunch)

        if restartServices {
            for f in formulae where f.serviceRunning {
                if let user = f.serviceUser, user != NSUserName() {
                    appendLog(.info, tr("Le service %@ a été démarré par l'utilisateur %@ : redémarrez-le vous-même avec sudo brew services restart %@.", f.name, user, f.name))
                    continue
                }
                let r = await runner.run(["services", "restart", f.name], timeout: 120, onLine: logSink)
                if !r.ok { appendLog(.error, tr("Le service %@ n'a pas redémarré : %@", f.name, r.failureSummary)) }
            }
        }

        await reload()
        let stillOutdated = Set(outdatedPackages.map(\.name))
        let failedNames = Set(failures).intersection(stillOutdated)
        let succeeded = list.filter { !stillOutdated.contains($0.name) }
        // Une mise à jour arrêtée à la demande n'est pas un échec.
        if !failedNames.isEmpty, gen == generation {
            let failed = list.filter { failedNames.contains($0.name) }
            let cut = failedNames.isSubset(of: cutDownloads)
            upgradeFailure = UpgradeFailure(versions: Dictionary(failed.map { ($0.id, $0.latestVersion) }) { $1 }, downloadCut: cut,
                                            retryAt: isAutomatic ? Date().addingTimeInterval(cut ? 15 * 60 : 6 * 3600) : nil)
        }
        if isAutomatic {
            for p in list where failedNames.contains(p.name) {
                autoRetryAt[p.id] = Date().addingTimeInterval(cutDownloads.contains(p.name) ? 15 * 60 : 6 * 3600)
            }
            if notifyNewUpdates, !succeeded.isEmpty { notifyAutoUpgrade(succeeded, failed: failedNames.count) }
        }
        // Les paquets vraiment mis à jour : une app ouverte laissée de côté n'est pas comptée.
        let upgraded = succeeded.count
        /// Noms affichés (« Docker Desktop ») des paquets en échec, à partir de leurs identifiants brew.
        func titles(_ names: Set<String>) -> String {
            list.filter { names.contains($0.name) }.map(\.title).sorted().joined(separator: ", ")
        }
        if failedNames.isEmpty {
            if upgraded > 0 {
                appendLog(.success, trn(upgraded, "Terminé : %d paquet mis à jour.", "Terminé : %d paquets mis à jour."))
            }
        } else if isAutomatic {
            let cut = failedNames.intersection(cutDownloads)
            let others = failedNames.subtracting(cutDownloads)
            if !cut.isEmpty {
                appendLog(.error, tr("Le téléchargement a été coupé pour : %@. Nouvel essai dans 15 minutes.", titles(cut)))
            }
            if !others.isEmpty {
                appendLog(.error, tr("La mise à jour automatique a échoué pour : %@. Nouvel essai dans 6 heures.", titles(others)))
            }
        } else {
            fail(tr("La mise à jour a échoué pour : %@.", titles(failedNames)))
        }
        if let selfPackage, gen == generation { startSelfUpdate(selfPackage) }
    }


    func runningApps(for p: BrewPackage) -> [NSRunningApplication] { runningApps(at: p.appPaths) }

    private func runningApps(at paths: [String]) -> [NSRunningApplication] {
        guard !paths.isEmpty else { return [] }
        return NSWorkspace.shared.runningApplications.filter { app in
            guard let path = app.bundleURL?.path else { return false }
            return paths.contains { Self.isInside(path, $0) }
        }
    }

    /// Le chemin est celui de l'app, ou d'un programme rangé dedans.
    private static func isInside(_ path: String, _ app: String) -> Bool { path == app || path.hasPrefix(app + "/") }

    private func relaunch(_ apps: [URL]) async {
        for url in apps {
            appendLog(.info, tr("Relance de %@…", url.deletingPathExtension().lastPathComponent))
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    private func quit(_ apps: [NSRunningApplication]) async -> Bool {
        for app in apps { app.terminate() }
        for _ in 0..<60 {
            if apps.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return apps.allSatisfy(\.isTerminated)
    }

    // MARK: Confier des apps à Homebrew

    private var handoverScan: Task<Void, Never>?

    /// Cherche les apps que Homebrew pourrait gérer, en arrière-plan (lecture seule).
    func refreshHandover() {
        guard runner != nil, loaded else { return }
        let previous = handoverScan
        handoverScan = Task { @MainActor in
            await previous?.value
            let online = isOnline
            let packages = packages
            let found = await Task.detached(priority: .background) {
                HandoverScanner.scan(catalog: await HomebrewCatalog.current(online: online), packages: packages)
            }.value
            #if TOURNAGE
            let marked = markOpen(Tournage.shared.retouche(found))
            #else
            let marked = markOpen(found)
            #endif
            if marked != handoverFound { handoverFound = marked }
        }
    }

    private func markOpen(_ apps: [HandoverApp]) -> [HandoverApp] {
        guard !apps.isEmpty else { return apps }
        let open = NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path }
        return apps.map { app in
            var app = app
            app.isOpen = open.contains { Self.isInside($0, app.path) }
            return app
        }
    }

    /// Apps à confier, après une nouvelle recherche (commande `brasseur handover`).
    func handoverAppsNow() async -> [HandoverApp] {
        refreshHandover()
        await handoverScan?.value
        return handoverApps
    }

    func ignoreHandover(_ app: HandoverApp) { handoverIgnored[app.bundleID] = app.title }
    func clearHandoverIgnored(_ bundleID: String) { handoverIgnored[bundleID] = nil }

    static func handoverLabel(_ app: HandoverApp) -> String { tr("Passage de %@ à Homebrew", app.title) }

    /// Confie des apps à Homebrew : il les rattache, et les remplace par sa version si elles sont en retard.
    /// - Parameter approvedToClose: apps ouvertes que la personne a accepté de fermer puis relancer.
    func handOver(_ requests: [HandoverRequest], approvedToClose: Set<String> = []) {
        Task { @MainActor in await self.requestHandover(requests, approvedToClose: approvedToClose) }
    }

    /// Faux si rien n'a été mis en file (annulé, ou apps déjà en cours).
    @discardableResult
    func requestHandover(_ requests: [HandoverRequest], approvedToClose: Set<String>) async -> Bool {
        var requests = requests.filter { !isActiveOrQueued($0.app.id) }
        var password: String?
        let admins = requests.filter(\.app.needsPassword)
        if !admins.isEmpty {
            switch await AdminPasswordPrompt.ask(operations: admins.map { Self.handoverLabel($0.app) },
                                                 allowSkip: admins.count < requests.count) {
            case .password(let secret): password = secret
            case .skip: requests.removeAll { $0.app.needsPassword }
            case .cancel: return false
            }
        }
        guard !requests.isEmpty else { return false }
        queuedIDs.formUnion(requests.map(\.app.id))
        enqueue(requests.count == 1 ? Self.handoverLabel(requests[0].app)
                                    : tr("Passage de %d apps à Homebrew", requests.count)) { [requests] in
            await self.performHandover(requests, approvedToClose: approvedToClose, password: password)
        }
        return true
    }

    private func performHandover(_ requests: [HandoverRequest], approvedToClose: Set<String>, password: String?) async {
        defer { queuedIDs.subtract(requests.map(\.app.id)) }
        guard isOnline else { fail(tr("Pas de connexion réseau : impossible de confier des apps à Homebrew.")); return }
        let gen = generation
        var done: [HandoverApp] = []
        var failures: [(app: HandoverApp, reason: HandoverFailure)] = []
        for (index, request) in requests.enumerated() where gen == generation {
            let app = request.app
            queuedIDs.remove(app.id)
            activeIDs.insert(app.id)
            defer { activeIDs.remove(app.id) }
            if requests.count > 1 {
                currentTask = Self.handoverLabel(app) + " (" + tr("%d sur %d", index + 1, requests.count) + ")"
            }
            switch await handOverWithBackup(request, mayClose: approvedToClose.contains(app.id), password: password, gen: gen) {
            case nil: done.append(app)
            case .stopped: break
            case let reason?: failures.append((app, reason))
            }
        }
        await reload()
        let ids = Set(done.map(\.id))
        handoverFound.removeAll { ids.contains($0.id) }
        if !done.isEmpty {
            appendLog(.success, tr("Géré par Homebrew maintenant : %@.", done.map(\.title).joined(separator: ", ")))
        }
        guard !failures.isEmpty else { return }
        func titles(_ reason: HandoverFailure) -> String {
            failures.filter { $0.reason == reason }.map(\.app.title).joined(separator: ", ")
        }
        var lines = failures.compactMap { if case .other(let text) = $0.reason { text } else { nil } }
        let byBrew = titles(.brew), byMacOS = titles(.appManagement)
        if !byBrew.isEmpty { lines.append(tr("Homebrew n'a pas pu prendre en charge : %@. La raison est dans le journal.", byBrew)) }
        if !byMacOS.isEmpty { lines.append(tr("macOS empêche Brasseur de modifier %@. Autorisez Brasseur dans « Gestion des apps », puis réessayez.", byMacOS)) }
        fail(lines.joined(separator: "\n"), fix: byMacOS.isEmpty ? nil : .appManagement)
    }

    /// Confie une app ; renvoie la raison d'un échec, ou nil si tout s'est bien passé.
    /// - Parameter gen: après « Arrêter », `generation` n'a plus cette valeur : plus rien ne doit toucher à l'app.
    private func handOverWithBackup(_ request: HandoverRequest, mayClose: Bool, password: String?, gen: Int) async -> HandoverFailure? {
        let app = request.app, token = request.cask.token
        // Le catalogue peut dater d'un jour : brew donne la version qu'il va vraiment installer.
        let cask = await details(.cask, token)
        guard gen == generation else { return .stopped }
        guard let runner, let cask else {
            return .other(tr("%@ : Homebrew n'a pas répondu, réessayez plus tard.", app.title))
        }
        let policy: BrewRunner.PasswordPolicy = password.map { .provided($0) } ?? .prompt(operation: Self.handoverLabel(app))
        // --appdir : sans lui, brew chercherait dans /Applications une app rangée dans le dossier personnel.
        func install(_ option: String) async -> CommandResult {
            await runner.runRetryingBusyImage(["install", "--cask", option, "--yes", "--appdir=" + app.folder, token],
                                              cancellable: true, password: policy, onLine: logSink)
        }

        let backup: AppBackup
        do {
            backup = try await Task.detached { try AppBackup(of: app.path) }.value
        } catch {
            return .other(tr("%@ n'a pas été confié à Homebrew : %@", app.title, error.localizedDescription))
        }
        let failure = await adoptOrReplace(app, with: cask, mayClose: mayClose, gen: gen, install: install)
        do {
            try await Task.detached {
                try backup.restoreIfMissing()
                backup.discard()
            }.value
        } catch {
            // La copie reste en place : c'est la seule.
            return .other(tr("%@ n'a pas pu être remis à sa place : %@", app.title, error.localizedDescription))
        }
        return failure
    }

    /// Rattache l'app si elle est à jour, sinon la remplace par la version de Homebrew.
    private func adoptOrReplace(_ app: HandoverApp, with cask: PackageDetails, mayClose: Bool, gen: Int,
                                install: (String) async -> CommandResult) async -> HandoverFailure? {
        func failure(_ r: CommandResult) -> HandoverFailure {
            if r.cancelled || gen != generation { return .stopped }
            if r.timedOut { return .other(tr("%@ n'a pas été confié à Homebrew : %@", app.title, r.failureSummary)) }
            return r.deniedByMacOS ? .appManagement : .brew
        }

        guard gen == generation else { return .stopped }
        let installed = HandoverScanner.version(ofAppAt: app.path)
        if !HandoverScanner.mustReplace(installed: installed, latest: cask.version, autoUpdates: cask.autoUpdates) {
            let r = await install("--adopt")
            if r.ok { return nil }
            // brew refait les droits de l'app rattachée : sans l'autorisation « Gestion des apps », macOS l'en empêche,
            // même avec sudo. Remplacer une app entière reste permis.
            let reason = failure(r)
            guard reason == .appManagement || (reason == .brew && r.appDiffersFromCask) else { return reason }
            // Même version : celle de Homebrew peut prendre sa place. Sinon, ce serait peut-être un retour en arrière.
            guard HandoverScanner.compare(installed, cask.version) == .same else {
                return reason == .appManagement ? reason
                    : .other(tr("%@ est plus récent que la version de Homebrew : réessayez quand Homebrew l'aura rattrapé.", app.title))
            }
            appendLog(.info, tr("%@ ne peut pas être pris en charge tel quel : Homebrew le remplace par la même version.", app.title))
        }

        let running = runningApps(at: [app.path])
        if !running.isEmpty {
            guard mayClose, quitAndRelaunch else {
                return .other(tr("%@ est ouvert : fermez-le, puis confiez-le à Homebrew.", app.title))
            }
            appendLog(.info, tr("Fermeture de %@…", app.title))
            guard await quit(running) else {
                return gen != generation ? .stopped : .other(tr("%@ ne s'est pas fermé, peut-être parce qu'il attend une réponse dans une de ses fenêtres.", app.title))
            }
        }
        // Arrêté pendant la fermeture : l'app n'est pas remplacée, seulement rouverte.
        guard gen == generation else {
            await relaunch(running.compactMap(\.bundleURL))
            return .stopped
        }
        let r = await install("--force")
        // Après un échec aussi : si brew a retiré l'app, elle est remise d'abord, et c'est à la personne de la rouvrir.
        if FileManager.default.fileExists(atPath: app.path) { await relaunch(running.compactMap(\.bundleURL)) }
        return r.ok ? nil : failure(r)
    }

    // MARK: Installer / désinstaller / entretien

    func install(_ kind: PackageKind, _ name: String, needsAdmin: Bool = false) {
        Task { @MainActor in await self.requestInstall(kind, name, needsAdmin: needsAdmin) }
    }

    /// Demande le mot de passe s'il le faut, puis met en file. Faux si la personne a annulé.
    @discardableResult
    func requestInstall(_ kind: PackageKind, _ name: String, needsAdmin: Bool) async -> Bool {
        var policy = BrewRunner.PasswordPolicy.prompt(operation: tr("Installation de %@", name))
        if needsAdmin {
            switch await AdminPasswordPrompt.ask(operations: [tr("Installation de %@", name)], allowSkip: false) {
            case .password(let secret): policy = .provided(secret)
            case .skip, .cancel: return false
            }
        }
        enqueueInstall(kind, name, policy: policy)
        return true
    }

    private func enqueueInstall(_ kind: PackageKind, _ name: String, policy: BrewRunner.PasswordPolicy) {
        enqueue(Self.installLabel(name)) {
            guard let runner = self.runner else { return }
            guard self.isOnline else { self.fail(tr("Pas de connexion réseau : installation impossible.")); return }
            let r = await runner.runRetryingBusyImage(["install", kind.flag, "--yes", name], cancellable: true,
                                                      password: policy, onLine: self.logSink)
            await self.reload()
            if r.ok { self.appendLog(.success, tr("%@ est installé.", name)) }
            else { self.fail(tr("L'installation de %@ a échoué : %@", name, r.failureSummary)) }
        }
    }

    // MARK: Liste d'apps (exporter, importer)

    /// Écrit la liste des apps et des formules installées, au format de Homebrew (Brewfile).
    func exportAppList(to url: URL) {
        Task { @MainActor in await exportAppListNow(to: url) }
    }

    @discardableResult
    func exportAppListNow(to url: URL) async -> Bool {
        guard let runner else { return false }
        // --no-restart : la liste dit quoi installer, pas quels services démarrer.
        let r = await runner.run(["bundle", "dump", "--file=-", "--tap", "--formula", "--cask", "--no-restart"], timeout: 120)
        guard r.ok, !r.stdout.isEmpty else {
            fail(tr("La liste d'apps n'a pas pu être exportée : %@", r.failureSummary))
            return false
        }
        do {
            // ~/.Brewfile est souvent un lien vers un autre dossier : le fichier visé est mis à jour, le lien reste.
            try r.stdout.write(to: url.resolvingSymlinksInPath(), options: .atomic)
            appendLog(.success, tr("Liste d'apps exportée : %@", url.path))
            return true
        } catch {
            fail(tr("La liste d'apps n'a pas pu être exportée : %@", error.localizedDescription))
            return false
        }
    }

    /// Ce qui manque sur ce Mac par rapport à une liste (lecture seule) ; nil si brew n'a pas répondu.
    func compare(_ list: AppList) async -> AppListComparison? {
        guard let runner else { return nil }
        // Sur un nouveau Mac, la recherche des apps installées sans Homebrew n'est peut-être pas finie.
        await handoverScan?.value
        let byHand = Set(handoverFound.flatMap(\.casks).map(\.token))
        return await list.compare(with: packages, runner: runner) { byHand.contains($0) }
    }

    /// Installe les paquets choisis dans une liste, l'un après l'autre : un échec n'arrête pas les suivants.
    func install(_ items: [AppListItem]) {
        Task { @MainActor in await self.requestInstall(items) }
    }

    @discardableResult
    func requestInstall(_ items: [AppListItem]) async -> Bool {
        var items = items.filter { !isActiveOrQueued($0.id) }
        var password: String?
        let admins = items.filter(\.needsAdmin)
        if !admins.isEmpty {
            switch await AdminPasswordPrompt.ask(operations: [Self.installLabel(admins.map(\.title).joined(separator: ", "))],
                                                 allowSkip: admins.count < items.count) {
            case .password(let secret): password = secret
            case .skip: items.removeAll(where: \.needsAdmin)
            case .cancel: return false
            }
        }
        guard !items.isEmpty else { return false }
        queuedIDs.formUnion(items.map(\.id))
        enqueue(items.count == 1 ? Self.installLabel(items[0].title)
                                 : tr("Installation de %d paquets", items.count)) { [items] in
            await self.performInstall(items, password: password)
        }
        return true
    }

    private func performInstall(_ items: [AppListItem], password: String?) async {
        defer { queuedIDs.subtract(items.map(\.id)) }
        guard let runner else { return }
        guard isOnline else { fail(tr("Pas de connexion réseau : installation impossible.")); return }
        // Une longue liste ne doit pas être coupée par la mise en veille automatique.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Installing an app list")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let gen = generation
        var done: [String] = []
        var failed: [(title: String, reason: String)] = []
        for (index, item) in items.enumerated() where gen == generation {
            queuedIDs.remove(item.id)
            activeIDs.insert(item.id)
            defer { activeIDs.remove(item.id) }
            let label = Self.installLabel(item.title)
            if items.count > 1 { currentTask = label + " (" + tr("%d sur %d", index + 1, items.count) + ")" }
            // Dépôt tiers à une adresse particulière : sans elle, brew irait chercher un autre dépôt, sur GitHub.
            if let tap = item.entry.tap, let url = item.entry.tapURL {
                let r = await runner.run(["tap", tap, url], cancellable: true, onLine: logSink)
                guard r.ok else {
                    if !r.cancelled { failed.append((item.title, r.failureSummary)) }
                    continue
                }
            }
            // Le mot de passe saisi ne sert qu'aux paquets annoncés dans la demande. Les autres le redemandent.
            let policy: BrewRunner.PasswordPolicy = item.needsAdmin ? password.map { .provided($0) } ?? .prompt(operation: label)
                                                                    : .prompt(operation: label)
            let r = await runner.runRetryingBusyImage(["install", item.entry.kind.flag, "--yes", item.entry.fullName],
                                                      cancellable: true, password: policy, onLine: logSink)
            if r.ok { done.append(item.title) } else if !r.cancelled { failed.append((item.title, r.failureSummary)) }
        }
        await reload()
        if !done.isEmpty {
            appendLog(.success, tr("Installé depuis la liste : %@.", done.joined(separator: ", ")))
        }
        if failed.count == 1 {
            fail(tr("L'installation de %@ a échoué : %@", failed[0].title, failed[0].reason))
        } else if !failed.isEmpty {
            fail(tr("%d paquets n'ont pas pu être installés : %@. La raison est dans le journal.",
                    failed.count, failed.map(\.title).joined(separator: ", ")))
        }
    }

    func uninstall(_ p: BrewPackage, zap: Bool = false) {
        Task { @MainActor in await self.requestUninstall(p, zap: zap) }
    }

    /// Demande le mot de passe s'il le faut, puis met en file. Faux si la personne a annulé.
    @discardableResult
    func requestUninstall(_ p: BrewPackage, zap: Bool) async -> Bool {
        var policy = BrewRunner.PasswordPolicy.prompt(operation: tr("Désinstallation de %@", p.title))
        if p.needsAdmin {
            switch await AdminPasswordPrompt.ask(operations: [tr("Désinstallation de %@", p.title)], allowSkip: false) {
            case .password(let secret): policy = .provided(secret)
            case .skip, .cancel: return false
            }
        }
        enqueueUninstall(p, zap: zap, policy: policy)
        return true
    }

    private func enqueueUninstall(_ p: BrewPackage, zap: Bool, policy: BrewRunner.PasswordPolicy) {
        enqueue(tr("Désinstallation de %@", p.title)) {
            guard let runner = self.runner else { return }
            var args = ["uninstall", p.kind.flag]
            if zap && p.kind == .cask { args.append("--zap") }
            var r = await runner.run(args + [p.name], cancellable: true,
                                     password: policy, onLine: self.logSink)
            // Un --zap arrêté en route laisse l'app rangée dans le Caskroom : brew refuse ensuite
            // toute désinstallation, sauf avec --force, qui efface cette copie.
            if !r.ok, !r.cancelled, p.kind == .cask, r.leftoverInCaskroom(prefix: runner.prefix) {
                self.appendLog(.info, tr("La désinstallation précédente de %@ s'est arrêtée en route : Brasseur la termine.", p.title))
                r = await runner.run(args + ["--force", p.name], cancellable: true,
                                     password: policy, onLine: self.logSink)
            }
            await self.reload()
            if r.ok { self.appendLog(.success, tr("%@ est désinstallé.", p.title)) }
            else if r.needsFullDiskAccess {
                self.fail(tr("%@ n'est pas entièrement désinstallé : macOS empêche Brasseur d'effacer certaines de ses données. Autorisez Brasseur dans « Accès complet au disque », puis réessayez.", p.title),
                          fix: .fullDiskAccess)
            }
            else { self.fail(tr("La désinstallation de %@ a échoué : %@", p.title, r.failureSummary)) }
        }
    }

    /// - Parameter automatic: nettoyage hebdomadaire, en tâche de fond et sans jamais demander de mot de passe
    ///   (celui donné il y a moins de 15 minutes sert s'il le faut).
    func cleanup(automatic: Bool = false) {
        enqueue(automatic ? tr("Suppression hebdomadaire des anciennes versions (brew cleanup)")
                          : tr("Suppression des anciennes versions (brew cleanup)")) {
            guard let runner = self.runner else { return }
            self.refreshUsage()
            let r = await runner.run(["cleanup"], extraEnv: self.inUseCleanupProtection(), cancellable: true,
                                     password: automatic ? (AdminPasswordCache.shared.current.map { .provided($0) } ?? .denied)
                                                         : .prompt(operation: tr("Suppression des anciennes versions (brew cleanup)")),
                                     priority: automatic ? .background : .utility, onLine: self.logSink)
            let freed = r.stdoutString.split(separator: "\n").last { $0.contains("freed approximately") }
            self.appendLog(r.ok ? .success : .error, r.ok ? (freed.map(String.init) ?? tr("Anciennes versions supprimées.")) : r.failureSummary)
            if r.ok, !automatic { self.defaults.set(Date(), forKey: Keys.lastCleanup) }
            // Les anciennes versions des formules ont pu disparaître : leurs tailles sont recalculées.
            if r.ok {
                self.packages = self.packages.map { p in
                    var p = p
                    if p.kind == .formula { p.size = nil }
                    return p
                }
                self.computeMissingSizes()
            }
        }
    }

    /// brew doctor : vérification de l'installation Homebrew. Le résultat s'affiche dans le journal.
    func doctor() {
        WindowState.shared.section = .log
        enqueue(Self.doctorLabel) {
            guard let runner = self.runner else { return }
            let r = await runner.run(["doctor"], timeout: 300, cancellable: true, onLine: self.logSink)
            if r.cancelled { return }
            let text = r.stderr + "\n" + r.stdoutString
            let warnings = text.split(separator: "\n").filter { $0.hasPrefix("Warning:") }.count
            if r.status == 0 {
                self.appendLog(.success, tr("brew doctor n'a trouvé aucun problème."))
            } else if warnings > 0 {
                self.appendLog(.error, trn(warnings, "brew doctor a trouvé %d problème possible, décrit ci-dessus.",
                                           "brew doctor a trouvé %d problèmes possibles, décrits ci-dessus."))
            } else {
                self.appendLog(.error, tr("brew doctor a échoué : %@", r.failureSummary))
            }
        }
    }

    func autoremove() {
        enqueue(tr("Suppression des dépendances inutiles (brew autoremove)")) {
            guard let runner = self.runner else { return }
            let r = await runner.run(["autoremove"], cancellable: true,
                                     password: .prompt(operation: tr("Suppression des dépendances inutiles (brew autoremove)")), onLine: self.logSink)
            await self.reload()
            self.appendLog(r.ok ? .success : .error, r.ok ? tr("Dépendances inutiles supprimées.") : r.failureSummary)
        }
    }

    func setIgnored(_ p: BrewPackage, _ value: Bool) {
        if value { ignored.insert(p.id) } else { ignored.remove(p.id) }
    }

    func clearIgnored(_ id: String) { ignored.remove(id) }

    // MARK: Recherche (lecture seule, hors file)

    /// Paquets à découvrir quand la recherche est vide, réduits à ceux que brew connaît sur ce Mac :
    /// un paquet supprimé ou renommé ferait échouer tout l'appel `brew info` qui suit.
    func trends() async -> HomebrewTrends? {
        guard let runner, let trends = await HomebrewTrendsSource.current(online: isOnline) else { return nil }
        async let casks = runner.run(["casks"], timeout: 60)
        async let formulae = runner.run(["formulae"], timeout: 60)
        let (c, f) = await (casks, formulae)
        func names(_ r: CommandResult) -> Set<String> {
            Set(r.stdoutString.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        let known: [PackageKind: Set<String>] = [.cask: names(c), .formula: names(f)]
        func keep(_ list: [TrendItem]) -> [TrendItem] { list.filter { known[$0.kind]?.contains($0.name) == true } }
        return HomebrewTrends(popular: keep(trends.popular), rising: keep(trends.rising))
    }

    func search(_ query: String) async -> Result<[SearchResult], Error> {
        guard let runner else { return .success([]) }
        // `--desc` cherche dans le nom et la description des casks, mais seulement dans la description
        // des formules : une recherche par nom de formule en parallèle.
        async let byName = runner.run(["search", "--formula", query], timeout: 60)
        async let byDesc = runner.run(["search", "--desc", query], timeout: 60)
        let (n, d) = await (byName, byDesc)
        var seen = Set<String>()
        var results: [SearchResult] = []
        // Les résultats par description d'abord : ils portent la description.
        for r in BrewParser.searchResults(d.stdoutString) + BrewParser.searchResults(n.stdoutString, defaultKind: .formula)
        where seen.insert(r.id).inserted {
            results.append(r)
        }
        if !results.isEmpty || n.ok || d.ok { return .success(results) }
        // brew sort en erreur quand rien ne correspond.
        let stderr = n.stderr + d.stderr
        if stderr.contains("No formulae or casks found") || stderr.contains("No formula") { return .success([]) }
        return .failure(NSError(domain: "Brasseur", code: Int(n.status),
                                userInfo: [NSLocalizedDescriptionKey: n.failureSummary]))
    }

    /// Site, description et besoin du mot de passe de paquets trouvés, en un seul appel (lecture seule).
    /// Clés : identifiants des paquets (`BrewPackage.makeID`).
    func summaries(_ kind: PackageKind, _ names: [String]) async -> [String: CaskSummary] {
        guard let runner, !names.isEmpty else { return [:] }
        let r = await runner.run(["info", "--json=v2", kind.flag] + names, timeout: 60)
        return BrewParser.summaries(r.stdout)
    }

    func details(_ kind: PackageKind, _ name: String) async -> PackageDetails? {
        guard let runner else { return nil }
        let r = await runner.run(["info", "--json=v2", kind.flag, name], timeout: 60)
        guard r.ok else { return nil }
        return BrewParser.details(r.stdout, kind: kind)
    }

    // MARK: File d'opérations

    /// - Parameter allowsAhead: un téléchargement en avance peut tourner à côté (mise à jour) ; sinon, il est arrêté
    ///   avant l'opération, puis repris après.
    private func enqueue(_ label: String, allowsAhead: Bool = false, _ operation: @escaping @MainActor () async -> Void) {
        pendingTasks.append(label)
        let previous = queueTail
        let gen = generation
        queueTail = Task { @MainActor in
            await previous?.value
            if let idx = self.pendingTasks.firstIndex(of: label) { self.pendingTasks.remove(at: idx) }
            guard gen == self.generation else {
                if label == Self.checkLabel { self.checkQueued = false }
                return
            }
            self.currentTask = label
            self.queueAllowsAhead = allowsAhead
            if !allowsAhead { await self.stopDownloadAhead() }
            self.appendLog(.section, label)
            await operation()
            DownloadMeter.shared.stop()
            self.queueAllowsAhead = false
            self.currentTask = nil
            if self.pendingTasks.isEmpty {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(3))
                    self.maybeAutoUpgrade()
                    self.maybeDownloadAhead()
                }
            }
        }
    }

    /// Attend la fin de la dernière opération mise en file, et donc de toutes celles d'avant.
    func waitForQueue() async {
        await queueTail?.value
    }

    /// Arrête l'opération en cours et vide la file.
    func cancelAll() {
        generation += 1
        runner?.cancelAll()
        // « Arrêter » vaut aussi pour le téléchargement en avance : il reprendra dans 15 minutes.
        aheadPausedUntil = Date().addingTimeInterval(15 * 60)
        queuedIDs.removeAll()
        appendLog(.error, tr("Opérations arrêtées à votre demande."))
    }

    // MARK: Journal

    private var logSink: @Sendable (String, Bool) -> Void {
        { [weak self] line, isError in
            Task { @MainActor in
                guard let self else { return }
                self.appendLog(isError && line.hasPrefix("Error") ? .error : .output, line)
                // Publié seulement quand la ligne fait avancer un paquet, pas à chaque ligne de brew.
                if var progress = self.progress {
                    progress.read(line)
                    if progress != self.progress { self.progress = progress }
                }
                if self.currentTask != nil, let runner = self.runner { DownloadMeter.shared.read(line, runner: runner) }
            }
        }
    }

    /// Le journal vit dans LogStore : une ligne ajoutée ne publie aucun changement d'AppModel.
    func appendLog(_ kind: LogLine.Kind, _ text: String) {
        #if TOURNAGE
        FileHandle.standardError.write(Data("JOURNAL \(text)\n".utf8))
        #endif
        LogStore.shared.append(LogLine(kind: kind, text: text))
    }

    func fail(_ message: String, fix: Permission? = nil) {
        lastOperationError = OperationError(text: message, fix: fix)
        appendLog(.error, message)
    }

    // MARK: Dock, notifications, ouverture de session

    /// La pastille de l'icône du Dock est tenue par DockTileController.
    /// Sans « Afficher l'icône dans le Dock », Brasseur y passe quand même tant que sa fenêtre est ouverte,
    /// comme une app normale (Dock, ⌘-Tab, barre des menus de l'app), et en sort quand elle se ferme.
    func applyDockPolicy() {
        guard let app = NSApp else { return }
        let windowOpen = app.windows.contains { !($0 is NSPanel) && $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }
        let policy: NSApplication.ActivationPolicy = showInDock || windowOpen ? .regular : .accessory
        guard app.activationPolicy() != policy else { return }
        app.setActivationPolicy(policy)
        // Sans cela, la barre des menus de l'app n'apparaît qu'après un passage par une autre app.
        if policy == .regular && windowOpen { app.activate() }
    }

    private var windowObservers: [NSObjectProtocol] = []

    /// Suit l'ouverture et la fermeture des fenêtres pour applyDockPolicy.
    private func observeWindows() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification] {
            windowObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                // À willClose, la fenêtre est encore visible : on attend qu'elle soit fermée.
                DispatchQueue.main.async { MainActor.assumeIsolated { AppModel.shared.applyDockPolicy() } }
            })
        }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                fail(tr("Impossible de régler le lancement à l'ouverture de session : %@", error.localizedDescription))
            }
            objectWillChange.send()
        }
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge]) { _, _ in }
    }

    private func notifyAutoUpgrade(_ done: [BrewPackage], failed: Int) {
        let content = UNMutableNotificationContent()
        content.title = trn(done.count, "%d paquet mis à jour", "%d paquets mis à jour")
        content.body = done.prefix(6).map(\.title).joined(separator: ", ")
            + (done.count > 6 ? "…" : "")
            + (failed > 0 ? "\n" + trn(failed, "%d paquet n'a pas pu être mis à jour : le journal de Brasseur explique pourquoi.",
                                       "%d paquets n'ont pas pu être mis à jour : le journal de Brasseur explique pourquoi.") : "")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func notify(_ fresh: [BrewPackage]) {
        let content = UNMutableNotificationContent()
        content.title = trn(fresh.count, "%d nouvelle mise à jour", "%d nouvelles mises à jour")
        content.body = fresh.prefix(6).map { "\($0.title) \($0.versionChange)" }
            .joined(separator: "\n") + (fresh.count > 6 ? "\n…" : "")
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
