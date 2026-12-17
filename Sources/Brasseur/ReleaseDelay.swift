import Foundation

// Délai avant la mise à jour des apps : le calcul, sans réseau, sans disque et sans horloge (l'heure est un paramètre).
// Vérifié par `Brasseur --selftest --delay-test`.

/// Réglage « Attendre avant de mettre à jour une app », en heures. Les formules n'attendent jamais.
enum ReleaseDelay: Int, CaseIterable, Identifiable {
    case none = 0, day = 24, threeDays = 72

    var id: Self { self }
    var label: String {
        switch self {
        case .none: return tr("Non")
        case .day: return tr("24 h")
        case .threeDays: return tr("3 jours")
        }
    }
    var interval: TimeInterval { Double(rawValue) * 3600 }

    /// Une app qui sort des versions trop vite pour finir une attente est mise à jour au bout de 7 jours.
    static let limit: TimeInterval = 7 * 24 * 3600
    /// Une version « toutes les 24 h » sort parfois quelques minutes plus tard : sans cette marge,
    /// la série serait coupée et le compte des 7 jours repartirait de zéro.
    static let margin: TimeInterval = 3600

    /// Fin de l'attente de la dernière version.
    /// - Parameter releases: dates de sortie, de la plus récente à la plus ancienne, sans la version installée.
    /// - Returns: la date, et ce qu'elle serait sans la règle des 7 jours ; nil sans aucune date.
    func end(of releases: [Date]) -> (date: Date, withoutLimit: Date)? {
        guard let latest = releases.first else { return nil }
        var first = latest
        for date in releases.dropFirst() {
            guard first.timeIntervalSince(date) <= interval + Self.margin else { break }
            first = min(first, date)
        }
        let full = latest.addingTimeInterval(interval)
        return (min(full, first.addingTimeInterval(Self.limit)), full)
    }
}

/// Versions d'un cask lues dans son historique, de la plus récente à la plus ancienne.
struct ReleaseHistory {
    struct Entry: Equatable {
        /// Version écrite dans l'historique, ou nil pour un commit qui ne sort pas de version.
        let version: String?
        let date: Date
    }

    var entries: [Entry]

    /// « vlc 3.0.24 », « telegram 13.5.0,283726 », « temurin 27 (arm only) » ; pas « vlc: quit before uninstall ».
    static func version(inTitle title: String) -> String? {
        let words = title.split(whereSeparator: \.isWhitespace)
        guard words.count == 2 || (words.count > 2 && words[2].hasPrefix("(")),
              !words[0].hasSuffix(":"), words[1].contains(where: \.isNumber) else { return nil }
        return String(words[1])
    }

    /// Dates de sortie de `latest` puis des versions qui la séparent de `installed`.
    /// Vide si l'historique ne dit pas quand `latest` est sortie.
    func releases(latest: String, installed: String) -> (dates: [Date], reachesInstalled: Bool) {
        guard let index = index(of: latest, installed: installed) else { return ([], false) }
        var dates = [entries[index].date]
        for entry in entries[(index + 1)...] {
            guard let version = entry.version else { continue }
            if version == installed || version == BrewPackage.shortVersion(installed) { return (dates, true) }
            // Une autre lignée du même cask (« raycast 1.104.39 (Ventura-Sequoia) » entre deux 2.x) n'est pas une étape.
            if HandoverScanner.compare(version, latest) == .newer || HandoverScanner.compare(version, installed) == .older { continue }
            dates.append(entry.date)
        }
        return (dates, false)
    }

    private func index(of latest: String, installed: String) -> Int? {
        if let exact = entries.firstIndex(where: { $0.version == latest }) { return exact }
        // Docker est en « 4.103.0,249122 », mais son titre s'arrête à la virgule.
        let short = BrewPackage.shortVersion(latest)
        let matches = entries.indices.filter { entries[$0].version == short }
        // Seul le numéro après la virgule change : un titre unique est celui de la version installée.
        if short == BrewPackage.shortVersion(installed), matches.count < 2 { return nil }
        return matches.first
    }
}

/// Ce que Brasseur sait d'un cask en retard, gardé sur le disque.
struct ReleaseRecord: Codable, Equatable {
    let latest: String
    let installed: String
    /// Quand Brasseur a vu cette version, puis les précédentes, depuis la version installée.
    /// Une version est toujours sortie avant d'être vue : ces dates suffisent quand celles de sortie manquent.
    var seen: [Date]
    /// Dates de sortie ; nil tant que l'historique n'a pas été lu, vide s'il ne les donne pas.
    var published: [Date]?
    /// Dernière recherche de mises à jour qui ne proposait pas encore cette version, et celle d'avant toute la série.
    /// Rien n'a pu sortir plus tôt : la date d'un commit, choisie par son auteur, ne suffit pas à finir l'attente.
    var notBefore: Date?
    var seriesNotBefore: Date?

    /// Horloge du Mac en retard, ou remise à l'heure : une date à venir devient maintenant, une fois pour toutes.
    /// L'attente ne dépasse donc jamais le délai choisi, et sa fin ne recule pas.
    mutating func clamp(to now: Date) {
        seen = seen.map { min($0, now) }
        published = published?.map { min($0, now) }
        notBefore = notBefore.map { min($0, now) }
        seriesNotBefore = seriesNotBefore.map { min($0, now) }
    }

    /// Note ce que l'historique a donné.
    mutating func read(_ history: ReleaseHistory) {
        // « :latest » n'a pas de numéro : l'historique ne peut rien en dire.
        guard latest != "latest" else { published = []; return }
        let dates = history.releases(latest: latest, installed: installed).dates
        published = dates.enumerated().map { max($1, ($0 == 0 ? notBefore : seriesNotBefore) ?? $1) }
        // Version introuvable : elle est forcément sortie avant le dernier changement du cask.
        if dates.isEmpty, let newest = history.entries.first?.date {
            seen[0] = min(seen[0], max(newest, notBefore ?? newest))
        }
    }
}

/// Attente d'une app : ce que la fenêtre, le menu et le journal en montrent.
struct ReleaseWait: Equatable, Sendable {
    let end: Date
    /// Sortie de la version, si elle est connue.
    let released: Date?
    /// « dans 2 jours » : gardé ici pour ne redessiner les vues que quand ce texte change.
    let remaining: String
}

/// Les casks en retard et leurs dates. Un cask mis à jour en sort.
struct ReleaseRecords: Codable, Equatable {
    private(set) var byID: [String: ReleaseRecord] = [:]
    /// Dernière recherche de mises à jour dont le résultat a été lu ici.
    private var checked: Date?

    subscript(id: String) -> ReleaseRecord? { byID[id] }

    /// Suit les casks en retard. Une nouvelle version attend à son tour, et ses dates sont à redemander.
    /// - Parameters:
    ///   - checked: la recherche de mises à jour qui a donné cette liste, si elle vient d'être lue.
    ///   - complete: false si la liste n'a pas pu être lue en entier : une app absente n'est pas oubliée.
    mutating func track(_ casks: [BrewPackage], checked: Date? = nil, complete: Bool = true, now: Date) {
        var next = complete ? [:] : byID
        for p in casks {
            let old = byID[p.id], sameInstalled = old?.installed == p.actualVersion
            var record: ReleaseRecord
            if let old, old.latest == p.latestVersion {
                // L'app s'est mise à jour seule vers une version intermédiaire : la série est à relire.
                record = sameInstalled ? old : ReleaseRecord(latest: old.latest, installed: p.actualVersion, seen: [old.seen[0]],
                                                             notBefore: old.notBefore, seriesNotBefore: old.notBefore)
            } else {
                record = ReleaseRecord(latest: p.latestVersion, installed: p.actualVersion,
                                       seen: [now] + (sameInstalled ? old?.seen ?? [] : []), notBefore: self.checked,
                                       seriesNotBefore: sameInstalled ? old?.seriesNotBefore : self.checked)
            }
            record.clamp(to: now)
            next[p.id] = record
        }
        byID = next
        if complete, let checked { self.checked = checked }
    }

    /// Une autre version a pu arriver pendant la demande : l'historique ne vaut que pour celle-là.
    mutating func read(_ history: ReleaseHistory, for cask: BrewPackage) {
        if byID[cask.id]?.latest == cask.latestVersion { byID[cask.id]?.read(history) }
    }

    private func end(_ record: ReleaseRecord, delay: ReleaseDelay) -> (date: Date, withoutLimit: Date)? {
        delay.end(of: record.published.flatMap { $0.isEmpty ? nil : $0 } ?? record.seen)
    }

    /// La règle des 7 jours vient de mettre fin à l'attente de cette app.
    func isCutShort(_ id: String, delay: ReleaseDelay, now: Date) -> Bool {
        guard delay != .none, let end = byID[id].flatMap({ end($0, delay: delay) }) else { return false }
        return end.date <= now && end.withoutLimit > now
    }

    /// Les casks qui attendent encore.
    func waits(delay: ReleaseDelay, now: Date) -> [String: ReleaseWait] {
        guard delay != .none else { return [:] }
        return byID.reduce(into: [:]) { result, item in
            guard let end = end(item.value, delay: delay)?.date, end > now else { return }
            result[item.key] = ReleaseWait(end: end, released: item.value.published?.first,
                                           remaining: Self.remaining(end.timeIntervalSince(now)))
        }
    }

    /// « dans 2 jours », « dans 5 h » : assez court pour une pastille.
    static func remaining(_ seconds: TimeInterval) -> String {
        let hours = Int((seconds / 3600).rounded(.up))
        if hours < 24 { return trn(hours, "dans %d h", "dans %d h") }
        return trn(Int((seconds / 86400).rounded()), "dans %d jour", "dans %d jours")
    }
}
