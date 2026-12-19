import Foundation

// Paquets à découvrir sur la page Recherche, d'après les statistiques publiques de Homebrew
// (formulae.brew.sh/analytics : installations anonymes des 30, 90 et 365 derniers jours).

/// Un paquet repéré dans les statistiques et ses chiffres : la description vient ensuite de `brew info`.
struct TrendItem: Codable, Hashable, Sendable {
    let kind: PackageKind
    let name: String
    /// Installations des 30 derniers jours (à la demande, pour une formule).
    let installs: Int
    /// Part des installations des 30 derniers jours divisée par celle des 60 jours d'avant (2 = deux fois plus).
    let rise: Double
    var id: String { BrewPackage.makeID(kind, name) }
}

/// Les deux listes, de la plus forte à la plus faible, apps et formules mêlées.
struct HomebrewTrends: Codable, Sendable {
    /// Les plus installés sur 30 jours, rangés selon leur nombre d'installations : le chiffre affiché
    /// à côté de chacun, pour que le classement se lise sans explication.
    let popular: [TrendItem]
    /// Ceux dont la part des installations a le plus grandi sur 30 jours, par rapport aux 60 jours d'avant.
    let rising: [TrendItem]
}

enum HomebrewTrendsSource {
    private static let base = "https://formulae.brew.sh/api/analytics/"
    private static let maxAge: TimeInterval = 24 * 3600
    private static let file = HomebrewCatalog.cacheDirectory.appendingPathComponent("tendances.json")

    /// Casks installés comme pièces d'autres apps (Microsoft Office, outils FUSE…), jamais choisis pour eux-mêmes.
    static let components: Set<String> = ["microsoft-auto-update", "fuse-t", "macfuse", "gstreamer-runtime"]
    /// Part minimale des installations de son type (0,05 %) : en dessous, un paquet est trop peu installé pour
    /// figurer dans une liste. Sert aussi de plancher à la part d'avant, pour qu'un paquet tout nouveau
    /// n'ait pas une hausse infinie.
    static let minShare = 0.0005
    /// Hausse minimale : la part des 30 derniers jours vaut au moins une fois et demie celle d'avant.
    static let minRise = 1.5
    /// Une formule installée surtout comme dépendance d'une autre (zstd, libffi…) n'est pas un choix des gens :
    /// on la garde quand au moins la moitié de ses installations ont été demandées.
    static let minRequested = 0.5
    /// Assez pour remplir les deux listes après avoir retiré ce qui est déjà installé sur le Mac.
    static let keep = 80

    /// Les listes, recalculées si elles ont plus d'un jour. Hors ligne ou en cas d'échec : les dernières connues.
    static func current(online: Bool) async -> HomebrewTrends? {
        let modified = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        if let modified, Date().timeIntervalSince(modified) < maxAge, let saved = load() { return saved }
        if online, let fresh = await download() { return fresh }
        return load()
    }

    private static func load() -> HomebrewTrends? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(HomebrewTrends.self, from: data)
    }

    private static func download() async -> HomebrewTrends? {
        let session = URLSession(configuration: .ephemeral)   // fichiers de 1 à 2 Mo : rien dans le cache d'URLSession
        defer { session.finishTasksAndInvalidate() }
        async let casks30 = fetch("cask-install/30d", session)
        async let casks90 = fetch("cask-install/90d", session)
        async let requested30 = fetch("install-on-request/30d", session)
        async let requested90 = fetch("install-on-request/90d", session)
        async let installed30 = fetch("install/30d", session)
        guard let c30 = await casks30, let c90 = await casks90, let r30 = await requested30,
              let r90 = await requested90, let i30 = await installed30 else { return nil }
        let trends = compute(casks: (c30, c90), formulae: (r30, r90), formulaeInstalls: i30)
        guard !trends.popular.isEmpty else { return nil }
        if let data = try? JSONEncoder().encode(trends) {
            try? FileManager.default.createDirectory(at: HomebrewCatalog.cacheDirectory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return trends
    }

    private static func fetch(_ path: String, _ session: URLSession) async -> Analytics? {
        guard let url = URL(string: base + path + ".json"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Analytics.self, from: data)
    }

    /// Un fichier de statistiques : `{"total_count": 5012249, "items": [{"cask": "codex", "count": "511,408"}, …]}`.
    struct Analytics: Decodable {
        struct Item: Decodable {
            let cask: String?
            let formula: String?
            let count: String
            var name: String { cask ?? formula ?? "" }
            var value: Int { Int(count.replacingOccurrences(of: ",", with: "")) ?? 0 }
        }
        let total_count: Int
        let items: [Item]

        var counts: [String: Int] {
            Dictionary(items.map { ($0.name, $0.value) }, uniquingKeysWith: +)
        }
    }

    private struct Scored { let item: TrendItem; let score: Double }

    /// - Parameters:
    ///   - casks: installations de casks sur 30 et 90 jours.
    ///   - formulae: formules installées à la demande (pas comme dépendance), sur 30 et 90 jours.
    ///   - formulaeInstalls: toutes les installations de formules sur 30 jours, dépendances comprises.
    static func compute(casks: (Analytics, Analytics), formulae: (Analytics, Analytics),
                        formulaeInstalls: Analytics) -> HomebrewTrends {
        let c = scores(.cask, recent: casks.0, quarter: casks.1, installs: nil)
        let f = scores(.formula, recent: formulae.0, quarter: formulae.1, installs: formulaeInstalls)
        func ranked(_ list: [Scored]) -> [TrendItem] {
            // Une seule édition par paquet (python@3.13 et python@3.14) : la mieux placée.
            var seen = Set<String>()
            return list.sorted { $0.score > $1.score }
                .filter { seen.insert($0.item.id.components(separatedBy: "@")[0]).inserted }
                .prefix(keep).map(\.item)
        }
        return HomebrewTrends(popular: ranked(c.popular + f.popular), rising: ranked(c.rising + f.rising))
    }

    private static func scores(_ kind: PackageKind, recent: Analytics, quarter: Analytics,
                               installs: Analytics?) -> (popular: [Scored], rising: [Scored]) {
        let now = recent.counts, before = quarter.counts, all = installs?.counts
        let total = Double(max(recent.total_count, 1))
        // Les 60 jours d'avant = les 90 jours moins les 30 derniers.
        let totalBefore = Double(max(quarter.total_count - recent.total_count, 1))
        var popular: [Scored] = [], rising: [Scored] = []
        for (name, count) in now {
            // Paquet d'un tap tiers (« ublue-os/tap/… », parfois pour Linux) : brew ne le connaît pas sans ce tap.
            guard !name.isEmpty, !name.contains("/") else { continue }
            if kind == .cask, components.contains(name) { continue }
            // Édition « @latest », « @beta »… d'un paquet qui existe aussi sous son nom simple : un doublon.
            if let at = name.firstIndex(of: "@"), now[String(name[..<at])] != nil { continue }
            if let all, Double(count) < minRequested * Double(all[name] ?? count) { continue }
            let share = Double(count) / total
            guard share >= minShare else { continue }
            // Part et non nombre d'installations : le total change d'un mois à l'autre (celui des apps
            // a doublé fin 2026), et tout serait alors « en hausse ».
            let shareBefore = Double(max((before[name] ?? count) - count, 0)) / totalBefore
            let rise = share / max(shareBefore, minShare)
            let item = TrendItem(kind: kind, name: name, installs: count, rise: rise)
            popular.append(Scored(item: item, score: Double(count)))
            if rise >= minRise { rising.append(Scored(item: item, score: rise)) }
        }
        return (popular, rising)
    }
}
