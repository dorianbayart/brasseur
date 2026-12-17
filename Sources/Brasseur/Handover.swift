import Foundation

// Apps installées à la main que Homebrew pourrait gérer : le catalogue de Homebrew, puis la recherche sur le Mac.

/// Un cask du catalogue qui installe une app, réduit à ce qui sert à la reconnaître.
struct CatalogCask: Codable, Hashable, Sendable {
    let token: String
    let desc: String
    let homepage: String?
    let version: String
    let autoUpdates: Bool
    /// Ses mises à jour demanderont le mot de passe administrateur (mêmes règles que les paquets installés).
    let needsAdmin: Bool
    /// Noms des apps installées (« Ollama.app »).
    let apps: [String]
    /// Textes des directives `uninstall` et `zap`, en minuscules : l'identifiant de l'app s'y trouve presque toujours.
    let hints: [String]
    let conflicts: [String]

    /// Le cask cite l'identifiant de l'app, entier (« com.foo.app » ne vaut pas pour « com.foo.apple »).
    func mentions(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        guard !id.isEmpty else { return false }
        return hints.contains { hint in
            guard let range = hint.range(of: id) else { return false }
            let before = range.lowerBound > hint.startIndex ? hint[hint.index(before: range.lowerBound)] : " "
            let after = range.upperBound < hint.endIndex ? hint[range.upperBound] : " "
            return !before.isLetter && !before.isNumber && !after.isLetter && !after.isNumber
        }
    }
}

/// Liste publique des casks (formulae.brew.sh, le site d'où brew tire les siens). Brasseur n'en garde sur disque
/// qu'un résumé, relu à chaque recherche plutôt que gardé en mémoire.
enum HomebrewCatalog {
    private static let source = URL(string: "https://formulae.brew.sh/api/cask.json")!
    private static let maxAge: TimeInterval = 24 * 3600

    static let cacheDirectory = URL.cachesDirectory.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Brasseur")
    private static let file = cacheDirectory.appendingPathComponent("casks.json")

    private static func load() -> [CatalogCask]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([CatalogCask].self, from: data)
    }

    /// Le catalogue, téléchargé à nouveau s'il a plus d'un jour. Hors ligne ou en cas d'échec : le dernier connu.
    static func current(online: Bool) async -> [CatalogCask] {
        let modified = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        if let modified, Date().timeIntervalSince(modified) < maxAge, let saved = load() { return saved }
        if online, let fresh = await download() { return fresh }
        return load() ?? []
    }

    private static func download() async -> [CatalogCask]? {
        let session = URLSession(configuration: .ephemeral)   // pas de copie des 20 Mo dans le cache d'URLSession
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(from: source),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let casks = try? parse(data), !casks.isEmpty else { return nil }
        if let summary = try? JSONEncoder().encode(casks) {
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? summary.write(to: file, options: .atomic)
        }
        return casks
    }

    private struct Entry: Decodable {
        struct Conflicts: Decodable { let cask: [String]? }
        let token: String
        let desc: String?
        let homepage: String?
        let version: String?
        let auto_updates: Bool?
        let deprecated: Bool?
        let disabled: Bool?
        let conflicts_with: Conflicts?
        let artifacts: [ArtifactJSON]?
    }

    /// Garde les casks qu'on peut proposer : une app à déplacer, sans installeur, et qui a un avenir dans Homebrew.
    static func parse(_ data: Data) throws -> [CatalogCask] {
        try JSONDecoder().decode([Entry].self, from: data).compactMap { entry in
            let artifacts = entry.artifacts ?? []
            let apps = artifacts.compactMap(\.appTarget).map { ($0 as NSString).lastPathComponent }.filter { $0.hasSuffix(".app") }
            guard !apps.isEmpty, entry.deprecated != true, entry.disabled != true,
                  !artifacts.contains(where: \.isInstaller) else { return nil }
            return CatalogCask(token: entry.token, desc: entry.desc ?? "",
                               homepage: entry.homepage, version: entry.version ?? "", autoUpdates: entry.auto_updates ?? false,
                               needsAdmin: artifacts.contains(where: \.needsAdmin), apps: apps,
                               hints: artifacts.flatMap(\.hints).map { $0.lowercased() },
                               conflicts: entry.conflicts_with?.cask ?? [])
        }
    }
}

/// Une app installée sans Homebrew, et le ou les casks qui la connaissent.
struct HandoverApp: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let bundleID: String
    let version: String?
    /// Jamais vide ; plusieurs quand Homebrew a plusieurs éditions de la même app (godot et godot@3).
    let casks: [CatalogCask]
    /// L'app n'appartient pas à l'utilisateur : brew demandera le mot de passe administrateur pour la remplacer.
    let needsPassword: Bool
    var isOpen = false

    var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    var folder: String { (path as NSString).deletingLastPathComponent }
    /// Une fois confiée, ses mises à jour demanderont le mot de passe, quelle que soit l'édition choisie.
    var updatesNeedAdmin: Bool { casks.allSatisfy(\.needsAdmin) }
    var requests: [HandoverRequest] { casks.map { HandoverRequest(app: self, cask: $0) } }
    /// La demande, quand il n'y a pas de cask à choisir.
    var onlyRequest: HandoverRequest? { casks.count == 1 ? requests[0] : nil }
}

/// Une app et le cask auquel la confier.
struct HandoverRequest: Sendable {
    let app: HandoverApp
    let cask: CatalogCask

    /// L'app sera remplacée par la version de Homebrew, et pas seulement rattachée.
    var replacesApp: Bool {
        HandoverScanner.mustReplace(installed: app.version, latest: cask.version, autoUpdates: cask.autoUpdates)
    }
}

/// Pourquoi une app n'a pas été confiée.
enum HandoverFailure: Equatable {
    /// La personne a cliqué sur « Arrêter » : rien à signaler.
    case stopped
    /// brew a échoué : sa sortie est dans le journal.
    case brew
    /// macOS refuse que Brasseur modifie l'app, sans l'autorisation « Gestion des apps ».
    case appManagement
    case other(String)
}

enum VersionOrder: Equatable { case older, same, newer, unknown }

enum HandoverScanner {
    /// Dossiers où Homebrew pose les apps.
    static var folders: [String] { ["/Applications", NSHomeDirectory() + "/Applications"] }

    /// Les apps que Homebrew connaît et ne gère pas encore.
    static func scan(catalog: [CatalogCask], packages: [BrewPackage]) -> [HandoverApp] {
        let managed = Set(packages.flatMap(\.appPaths))
        let installed = Set(packages.filter { $0.kind == .cask }.map(\.name))
        var byApp: [String: [CatalogCask]] = [:]
        for cask in catalog where !installed.contains(cask.token) && installed.isDisjoint(with: cask.conflicts) {
            for app in Set(cask.apps) { byApp[app, default: []].append(cask) }
        }
        let files = FileManager.default
        var result: [HandoverApp] = []
        for folder in folders {
            for name in (try? files.contentsOfDirectory(atPath: folder)) ?? [] {
                let path = folder + "/" + name
                guard let sameName = byApp[name], !managed.contains(path),
                      (try? files.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeDirectory,
                      // L'App Store met ses apps à jour lui-même.
                      !files.fileExists(atPath: path + "/Contents/_MASReceipt/receipt"),
                      let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist"),
                      let bundleID = info["CFBundleIdentifier"] as? String,
                      // Apps d'Apple, et apps web de Safari (com.apple.Safari.WebApp…), au nom choisi par l'utilisateur.
                      !bundleID.lowercased().hasPrefix("com.apple.") else { continue }
                let version = version(in: info)
                // Le nom seul ne suffit pas : deux apps différentes peuvent s'appeler « Chat.app ».
                let casks = sameName.filter { $0.mentions(bundleID) && canAdopt(installed: version, cask: $0) }
                    .sorted { $0.token.localizedStandardCompare($1.token) == .orderedAscending }
                guard !casks.isEmpty else { continue }
                result.append(HandoverApp(path: path, bundleID: bundleID, version: version, casks: casks,
                                          needsPassword: !files.isWritableFile(atPath: path) || !files.isWritableFile(atPath: folder)))
            }
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func version(in info: NSDictionary) -> String? {
        // Quelques apps (Steam) n'ont que le second.
        ["CFBundleShortVersionString", "CFBundleVersion"].lazy
            .compactMap { (info[$0] as? String)?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    /// Version actuelle de l'app sur le disque.
    static func version(ofAppAt path: String) -> String? {
        NSDictionary(contentsOfFile: path + "/Contents/Info.plist").flatMap(version(in:))
    }

    /// Après `--adopt`, brew note la dernière version comme installée sans toucher à l'app : une app en retard
    /// le resterait. Il faut alors la remplacer. Une app plus récente que le cask ne l'est jamais.
    static func mustReplace(installed: String?, latest: String, autoUpdates: Bool) -> Bool {
        switch compare(installed, latest) {
        case .older: return true
        case .same, .newer: return false
        case .unknown: return !autoUpdates
        }
    }

    /// brew refuse une app plus récente que le cask, sauf si elle se met à jour elle-même.
    static func canAdopt(installed: String?, cask: CatalogCask) -> Bool {
        cask.autoUpdates || compare(installed, cask.version) != .newer
    }

    /// Compare les nombres en tête des deux versions (« 4.6.2 » et « 4.8,123 »).
    static func compare(_ installed: String?, _ latest: String) -> VersionOrder {
        guard let installed else { return .unknown }
        let a = numbers(installed), b = numbers(latest)
        guard !a.isEmpty, !b.isEmpty else { return .unknown }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y ? .older : .newer }
        }
        return .same
    }

    private static func numbers(_ version: String) -> [Int] {
        var result: [Int] = []
        for part in BrewPackage.shortVersion(version).split(whereSeparator: { ".-_ ".contains($0) }) {
            let part = result.isEmpty && part.hasPrefix("v") ? part.dropFirst() : part
            // « 31+1 » compte pour 31 : sans lui, une app récente passerait pour ancienne et serait rétrogradée.
            let digits = part.prefix { $0.isASCII && $0.isNumber }
            guard let number = Int(digits) else { break }
            result.append(number)
            if digits.count < part.count { break }
        }
        return result
    }
}

/// Copie d'une app, gardée le temps que brew la remplace. Sur un disque APFS elle est immédiate et ne prend pas de place.
struct AppBackup: Sendable {
    let original: String
    private let copy: URL

    private static let folder = HomebrewCatalog.cacheDirectory.appendingPathComponent("handover")

    init(of path: String) throws {
        let folder = Self.folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        original = path
        copy = folder.appendingPathComponent((path as NSString).lastPathComponent)
        do {
            try FileManager.default.copyItem(atPath: path, toPath: copy.path)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Remet l'app si brew l'a retirée sans poser la nouvelle.
    func restoreIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: original + "/Contents/Info.plist") else { return }
        if FileManager.default.fileExists(atPath: original) { try FileManager.default.removeItem(atPath: original) }
        try FileManager.default.copyItem(atPath: copy.path, toPath: original)
    }

    func discard() { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }

    /// Copies laissées par un arrêt brutal : supprimées seulement si l'app est bien à sa place.
    static func removeLeftovers() {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names {
            let item = folder.appendingPathComponent(name)
            let apps = (try? files.contentsOfDirectory(atPath: item.path)) ?? []
            if apps.allSatisfy({ app in HandoverScanner.folders.contains { files.fileExists(atPath: "\($0)/\(app)") } }) {
                try? files.removeItem(at: item)
            }
        }
    }
}
