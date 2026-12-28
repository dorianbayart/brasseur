import Foundation

enum PackageKind: String, Hashable, Sendable, Codable {
    case formula, cask

    /// Un seul couple de mots dans toute l'interface : « App » pour un cask, « Formule » pour une formule.
    /// « App » est ce que voit l'utilisateur du Mac ; « Formule » est le mot de Homebrew, que les développeurs
    /// connaissent, et il couvre aussi les bibliothèques (« outil en ligne de commande » serait faux pour elles).
    var label: String { self == .formula ? tr("Formule") : tr("App") }
    /// Info-bulle qui explique le mot aux deux publics.
    var help: String {
        self == .formula ? tr("Formule : un outil en ligne de commande ou une bibliothèque")
                         : tr("App pour Mac (un « cask » dans Homebrew)")
    }
    var flag: String { self == .formula ? "--formula" : "--cask" }
}

/// Un paquet installé, tel que brew le décrit, enrichi de son état d'utilisation.
struct BrewPackage: Identifiable, Hashable, Sendable {
    var id: String { Self.makeID(kind, name) }
    static func makeID(_ kind: PackageKind, _ name: String) -> String { "\(kind.rawValue):\(name)" }

    let kind: PackageKind
    let name: String
    let displayName: String
    let desc: String
    let homepage: String?
    let installedVersion: String
    var latestVersion: String
    var outdated: Bool
    /// En retard seulement si l'on inclut les casks qui se mettent à jour seuls (`--greedy`).
    var greedyOnly: Bool
    let pinned: Bool
    /// Formule installée à la main (pas seulement comme dépendance).
    let onRequest: Bool
    /// Formule installée seulement parce qu'un autre paquet en a besoin.
    var isDependency: Bool { kind == .formula && !onRequest }
    let autoUpdates: Bool
    /// brew demandera le mot de passe administrateur (installeur .pkg, désinstallation système,
    /// ou échec déjà constaté faute de mot de passe).
    var needsAdmin: Bool
    let deprecated: Bool
    /// Chemins des .app installés par le cask (ex. /Applications/Firefox.app).
    let appPaths: [String]
    var serviceStatus: String?
    var serviceUser: String?
    /// Formules dont le paquet a besoin : pour une formule, toutes (directes ou non, noms complets) ;
    /// pour un cask, seulement celles qu'il déclare (`depends_on formula:`).
    var runtimeDeps: [String] = []
    /// Casks dont un cask a besoin (`depends_on cask:`).
    var caskDeps: [String] = []
    /// Exécutables en cours d'exécution qui appartiennent à ce paquet.
    var runningProcesses: [String] = []
    /// Extensions du paquet lancées par macOS (widgets…) : signalées, mais ne bloquent rien.
    var runningExtensions: [String] = []
    /// Taille sur disque (nil tant qu'elle n'est pas calculée, ou inconnue pour un installeur .pkg).
    var size: Int64? = nil
    /// Tap d'un cask, et son fichier dans ce tap (« Casks/v/vlc.rb ») : son historique donne les dates de sortie.
    var tap: String? = nil
    var sourcePath: String? = nil
    /// Version lue dans l'app elle-même.
    var bundleVersion: String? = nil
    /// Nom avec le tap (« areguig/tap/ekiben ») : celui que donne `brew search` pour un tap tiers.
    var fullName: String? = nil
    /// Adresses du fichier que brew téléchargera : elles disent de quel paquet vient un téléchargement.
    var downloadURLs: [String] = []
    /// Dépendances directes de la version que brew installerait : elles ont pu changer depuis la version installée.
    var nextDeps: [String] = []
    /// Numéro de compatibilité de cette version-là : Homebrew le change quand ce qui utilise la formule doit être
    /// recompilé. nil si la formule n'en a pas.
    var compatibility: Int? = nil
    /// Numéro de compatibilité de chaque dépendance quand la version installée a été compilée.
    var depsCompatibility: [String: Int] = [:]

    /// Vrai si `name` désigne ce paquet, par son nom court ou par son nom avec le tap.
    func isNamed(_ name: String) -> Bool { self.name == name || fullName == name }

    /// Version vraiment installée : une app qui se met à jour seule dépasse celle que brew a notée.
    var actualVersion: String {
        guard let bundleVersion, HandoverScanner.compare(bundleVersion, installedVersion) == .newer,
              HandoverScanner.compare(bundleVersion, latestVersion) != .newer else { return installedVersion }
        return bundleVersion
    }

    var sizeForSort: Int64 { size ?? -1 }
    var kindLabel: String { kind.label }

    var serviceRunning: Bool { serviceStatus == "started" }
    var inUse: Bool { !runningProcesses.isEmpty || serviceRunning }
    var extensionActive: Bool { !runningExtensions.isEmpty }

    /// Fixe ce qui tourne ; vrai si quelque chose a changé.
    @discardableResult
    mutating func apply(_ usage: ProcessScanner.Usage?) -> Bool {
        let u = usage ?? .init()
        guard runningProcesses != u.processes || runningExtensions != u.extensions else { return false }
        runningProcesses = u.processes
        runningExtensions = u.extensions
        return true
    }
    var title: String { displayName.isEmpty ? name : displayName }

    /// Changement de version lisible, pour les menus, les notifications et la demande de mot de passe :
    /// sans le numéro de build des casks (« 4.101.0,247714 » → « 4.101.0 »), sauf s'il est seul à changer.
    var versionChange: String {
        let v = shortVersions
        return "\(v.installed) → \(v.latest)"
    }

    /// Les deux versions sous leur forme courte (mêmes règles que versionChange), pour les colonnes des tables ;
    /// la version complète reste dans l'info-bulle et dans l'inspecteur.
    var shortVersions: (installed: String, latest: String) {
        let from = Self.shortVersion(installedVersion), to = Self.shortVersion(latestVersion)
        return from == to ? (installedVersion, latestVersion) : (from, to)
    }

    static func shortVersion(_ version: String) -> String {
        version.split(separator: ",", maxSplits: 1).first.map(String.init) ?? version
    }

    var usageDescription: String {
        var parts: [String] = []
        if serviceRunning { parts.append(tr("service démarré avec brew services")) }
        if !runningProcesses.isEmpty { parts.append(tr("en cours d'exécution : %@", runningProcesses.joined(separator: ", "))) }
        return parts.joined(separator: " · ")
    }
}

struct SearchResult: Identifiable, Hashable, Sendable {
    var id: String { BrewPackage.makeID(kind, name) }
    let kind: PackageKind
    let name: String
    let displayName: String
    let desc: String
}

struct PackageDetails: Sendable {
    let kind: PackageKind
    let name: String
    let displayName: String
    let desc: String
    let version: String
    let homepage: String?
    let caveats: String?
    let dependencies: [String]
    let deprecated: Bool
    let disabled: Bool
    let autoUpdates: Bool
    var needsAdmin = false
    var lifecycle: Lifecycle? = nil
}

/// Ce qu'il faut savoir d'un paquet trouvé par la recherche, pour l'afficher (icône, description) et l'installer.
struct CaskSummary: Sendable {
    let homepage: String?
    let needsAdmin: Bool
    var desc = ""
    /// Nom de l'app (« Visual Studio Code ») ; vide pour une formule.
    var displayName = ""
    /// Obsolète ou désactivé dans Homebrew : rien à proposer.
    var retired = false
}

struct LogLine: Identifiable, Sendable {
    enum Kind: Sendable { case section, output, info, success, error }
    let id = UUID()
    let date = Date()
    let kind: Kind
    let text: String
}

/// Journal des commandes, à part d'AppModel : pendant une mise à jour, brew écrit des centaines de lignes,
/// et chacune ne doit redessiner que le journal, pas les tables, l'inspecteur, la barre d'état ni le menu.
/// On y écrit par `AppModel.appendLog` ; seul `LogView` l'observe.
@MainActor
final class LogStore: ObservableObject {
    static let shared = LogStore()
    static let limit = 5000
    /// Retrait des plus anciennes lignes par paquets : pas de décalage de tout le tableau à chaque ligne.
    private static let trimBatch = 500

    /// Pas de @Published : son accesseur recopierait le tableau entier à chaque ajout.
    /// objectWillChange est envoyé à la main avant chaque modification.
    private(set) var lines: [LogLine] = []

    private init() {}

    /// Abonnés aux nouvelles lignes : les commandes `brasseur` en cours, qui les renvoient au Terminal.
    private var listeners: [UUID: (LogLine) -> Void] = [:]

    func listen(_ handler: @escaping (LogLine) -> Void) -> UUID {
        let id = UUID()
        listeners[id] = handler
        return id
    }

    func stopListening(_ id: UUID) { listeners[id] = nil }

    func append(_ line: LogLine) {
        for handler in listeners.values { handler(line) }
        objectWillChange.send()
        // Jamais plus de `limit` lignes : arrivé à la limite, les `trimBatch` plus anciennes partent d'un coup.
        if lines.count >= Self.limit { lines.removeFirst(Self.trimBatch) }
        lines.append(line)
    }

    func clear() {
        objectWillChange.send()
        lines.removeAll()
    }
}

/// Réglage « Fréquence » de la recherche de mises à jour, en heures.
enum CheckInterval: Int, CaseIterable, Identifiable {
    case fourHours = 4, day = 24, week = 168

    /// Les versions jusqu'à la 1.3 proposaient 1, 3, 6, 12 et 24 heures : on prend le choix le plus proche.
    init(savedHours: Double) {
        switch savedHours {
        case ..<12: self = .fourHours
        case ...24: self = .day
        default: self = .week
        }
    }

    var id: Self { self }
    var label: String {
        switch self {
        case .fourHours: return tr("4 h")
        case .day: return tr("1 jour")
        case .week: return tr("7 jours")
        }
    }
    var interval: TimeInterval { Double(rawValue) * 3600 }
}

extension BrewPackage {
    /// Paquets (formules et casks) qui ont besoin de `package`, directement ou non : d'abord ceux installés
    /// à la main, puis les autres dépendances. Ne dépend pas du marquage « à la demande » de Homebrew.
    static func dependents(of package: BrewPackage, among packages: [BrewPackage]) -> [BrewPackage] {
        packages
            .filter { other in
                other.id != package.id
                    && allDependencies(of: other, among: packages).contains { $0.kind == package.kind && package.isNamed($0.name) }
            }
            .sorted { ($0.onRequest ? 0 : 1, $0.name) < ($1.onRequest ? 0 : 1, $1.name) }
    }

    /// Toutes les dépendances d'un paquet, directes ou non. Celles d'une formule sont déjà complètes ;
    /// un cask ne déclare que les siennes, on ajoute donc celles des paquets dont il a besoin.
    private static func allDependencies(of package: BrewPackage, among packages: [BrewPackage]) -> [(kind: PackageKind, name: String)] {
        if package.kind == .formula { return package.runtimeDeps.map { (.formula, $0) } }
        var found: [(kind: PackageKind, name: String)] = []
        var toVisit = package.runtimeDeps.map { (kind: PackageKind.formula, name: $0) }
            + package.caskDeps.map { (kind: PackageKind.cask, name: $0) }
        while let dep = toVisit.popLast() {
            guard !found.contains(where: { $0.kind == dep.kind && $0.name == dep.name }) else { continue }
            found.append(dep)
            guard let installed = packages.first(where: { $0.kind == dep.kind && $0.isNamed(dep.name) }) else { continue }
            toVisit += installed.runtimeDeps.map { (.formula, $0) } + installed.caskDeps.map { (.cask, $0) }
        }
        return found
    }
}
