import Foundation

/// Avancement d'une mise à jour, paquet par paquet, lu dans ce que brew écrit.
/// brew télécharge d'abord tout, un fichier après l'autre (« ==> Downloading https://… », puis « Downloaded to: … » ;
/// ou « ✔︎ Cask firefox (162.0) » quand il en télécharge plusieurs à la fois), puis installe les paquets un par un
/// (« ==> Upgrading firefox »). Ce qui est déjà téléchargé du fichier en cours vient de DownloadMeter.
struct UpgradeProgress: Equatable, Sendable {
    enum Step: Int, Sendable { case waiting, downloaded, installing, done, failed }
    struct Item: Equatable, Sendable {
        let id: String
        let kind: PackageKind
        let name: String
        let title: String
        var urls: [String] = []
        var step = Step.waiting
        var isOver: Bool { step == .done || step == .failed }
    }

    private(set) var items: [Item]
    /// Paquet dont le fichier se télécharge ; nil entre deux, ou pour le fichier d'une dépendance.
    private(set) var downloadingID: String?

    init(_ packages: [BrewPackage]) {
        items = packages.map { Item(id: $0.id, kind: $0.kind, name: $0.name, title: $0.title, urls: $0.downloadURLs) }
    }

    /// Le paquet dont brew s'occupe : celui qu'il installe, sinon celui qu'il télécharge, sinon le premier qu'il reste à télécharger.
    var current: Item? {
        items.first { $0.step == .installing } ?? items.first { $0.id == downloadingID }
            ?? items.first { $0.step == .waiting } ?? items.first { !$0.isOver }
    }

    /// Place du paquet en cours dans l'étape en cours : « 2 sur 5 ».
    var position: Int {
        guard let current else { return items.count }
        let passed = current.step == .waiting ? items.filter { $0.step != .waiting }.count : items.filter(\.isOver).count
        return min(passed + 1, items.count)
    }

    /// Part du travail faite, de 0 à 1 : la moitié pour le téléchargement, la moitié pour l'installation.
    /// - Parameter download: part téléchargée du fichier en cours, si elle est connue. Un téléchargement qui commence
    ///   compte déjà un peu : l'avancement ne recule pas quand cette part arrive.
    func fraction(download: Double? = nil) -> Double {
        guard !items.isEmpty else { return 0 }
        let total = items.reduce(0.0) { sum, item in
            switch item.step {
            case .waiting: return sum + (item.id == current?.id ? 0.5 * (0.2 + 0.8 * (download ?? 0)) : 0)
            case .downloaded: return sum + 0.5
            case .installing: return sum + 0.75
            case .done, .failed: return sum + 1
            }
        }
        return total / Double(items.count)
    }

    func step(_ id: String) -> Step? { items.first { $0.id == id }?.step }

    /// Lit une ligne de brew.
    mutating func read(_ line: String) {
        let text = line.trimmingCharacters(in: .whitespaces)
        let upgrading = "==> Upgrading "
        if text.hasPrefix(upgrading) {
            // « ==> Upgrading 2 outdated packages: » n'est pas un nom de paquet.
            guard let index = index(of: String(text.dropFirst(upgrading.count)), kind: nil) else { return }
            for i in items.indices where items[i].step == .installing { items[i].step = .done }
            items[index].step = .installing
            downloadingID = nil
            return
        }
        if let url = DownloadLines.url(in: text) {
            downloadingID = items.first { $0.step == .waiting && $0.urls.contains(url) }?.id
            return
        }
        if DownloadLines.isEnd(text) {
            if let i = items.firstIndex(where: { $0.id == downloadingID && $0.step == .waiting }) { items[i].step = .downloaded }
            downloadingID = nil
            return
        }
        // « ✔︎ Bottle ffmpeg (8.0.1) », « ✔︎ Cask firefox (162.0) », mais pas « Bottle Manifest ffmpeg (…) ».
        let words = text.split(separator: " ")
        // La coche de brew est suivie d'un sélecteur de variante : hasPrefix("✔") répondrait non.
        guard words.count >= 4, words[0].unicodeScalars.first == "\u{2714}", words[3].hasPrefix("(") else { return }
        let kind: PackageKind
        switch words[1] {
        case "Cask": kind = .cask
        case "Bottle", "Formula": kind = .formula
        default: return
        }
        if let index = index(of: String(words[2]), kind: kind), items[index].step == .waiting { items[index].step = .downloaded }
    }

    /// Fin d'une commande brew pour ces paquets. En cas d'échec, ceux que brew avait déjà installés restent réussis.
    mutating func finish(_ ids: [String], ok: Bool) {
        for i in items.indices where ids.contains(items[i].id) && !items[i].isOver { items[i].step = ok ? .done : .failed }
        if let id = downloadingID, ids.contains(id) { downloadingID = nil }
    }

    /// brew écrit parfois le nom complet (« user/tap/outil ») là où Brasseur a le nom court.
    private func index(of name: String, kind: PackageKind?) -> Int? {
        let short = name.split(separator: "/").last.map(String.init) ?? name
        return items.firstIndex { item in
            !item.isOver && (kind == nil || item.kind == kind)
                && (item.name == name || item.name.split(separator: "/").last.map(String.init) == short)
        }
    }
}

/// Paquets que la dernière mise à jour n'a pas réussi à installer.
struct UpgradeFailure: Equatable, Sendable {
    /// Version qui a échoué, par paquet : l'échec ne vaut plus pour la suivante.
    let versions: [String: String]
    let downloadCut: Bool
    /// Prochain essai automatique, ou nil après une mise à jour lancée à la main.
    let retryAt: Date?
}
