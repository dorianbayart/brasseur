import Foundation

// Liste d'apps à emporter sur un autre Mac : un Brewfile, le format de Homebrew (`brew bundle`).

/// Une app ou une formule nommée dans une liste.
struct AppListEntry: Hashable, Sendable {
    let kind: PackageKind
    /// Nom donné à brew : « firefox », ou « auteur/depot/app » pour un dépôt tiers.
    let fullName: String
    /// Commentaire placé au-dessus de la ligne : brew y écrit la description.
    var desc = ""
    /// Adresse du dépôt tiers, quand la liste en donne une.
    var tapURL: String?

    var name: String { fullName.split(separator: "/").last.map(String.init) ?? fullName }
    /// « auteur/depot », ou nil pour un paquet de Homebrew.
    var tap: String? {
        let parts = fullName.split(separator: "/")
        return parts.count == 3 ? parts.prefix(2).joined(separator: "/") : nil
    }
    var id: String { BrewPackage.makeID(kind, name) }
}

/// Le contenu d'un Brewfile, réduit aux apps et aux formules.
/// Un Brewfile est un programme Ruby, que `brew bundle` exécute. Brasseur n'exécute rien : il ne retient que les
/// lignes `tap`, `brew` et `cask`, et seulement avec des noms valides.
struct AppList: Sendable {
    private(set) var entries: [AppListEntry] = []
    /// Lignes d'un autre type (App Store, extensions VS Code…) ou illisibles, que Brasseur n'installe pas.
    private(set) var skipped = 0

    private static let line = try! NSRegularExpression(
        pattern: #"^(brew|cask|tap)[\s(]+(["'])([^"']+)\2(?:\s*,\s*(["'])([^"']+)\4)?"#)
    /// Jamais de tiret en tête : brew le prendrait pour une option.
    private static let name = try! NSRegularExpression(
        pattern: #"^[A-Za-z0-9][A-Za-z0-9@+._-]*(/[A-Za-z0-9][A-Za-z0-9@+._-]*/[A-Za-z0-9][A-Za-z0-9@+._-]*)?$"#)
    private static let others = ["mas", "vscode", "go", "cargo", "uv", "npm", "krew", "flatpak", "winget", "whalebrew"]
    /// Git sait aussi lancer des programmes (« ext:: ») : seules ces adresses sont acceptées.
    private static let addresses = ["https://", "ssh://", "git@"]

    init(_ text: String) {
        var taps: [String: String] = [:]
        var refused = Set<String>()
        var seen = Set<String>()
        var comment = ""
        let invisible = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))   // marque de début de fichier
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: invisible)
            if line.hasPrefix("#") {
                comment = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                continue
            }
            defer { comment = "" }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = Self.line.firstMatch(in: line, range: range),
                  let word = Range(match.range(at: 1), in: line), let value = Range(match.range(at: 3), in: line) else {
                let first = line.prefix { $0.isLetter || $0 == "_" }
                if Self.others.contains(String(first)) || ["brew", "cask"].contains(first) { skipped += 1 }
                continue
            }
            let target = line[value].lowercased()   // comme brew
            if line[word] == "tap" {
                guard let address = Range(match.range(at: 5), in: line).map({ String(line[$0]) }) else { continue }
                if Self.addresses.contains(where: address.hasPrefix) { taps[target] = address }
                else { refused.insert(target) }
                continue
            }
            let short = Self.withoutOfficialTap(target)
            guard Self.name.firstMatch(in: short, range: NSRange(short.startIndex..., in: short)) != nil else {
                skipped += 1
                continue
            }
            let entry = AppListEntry(kind: line[word] == "brew" ? .formula : .cask, fullName: short, desc: comment)
            if seen.insert(entry.id).inserted { entries.append(entry) }
        }
        // Les lignes `tap` peuvent venir après celles qui en dépendent.
        let all = entries
        entries = all.compactMap { entry in
            guard let tap = entry.tap else { return entry }
            if refused.contains(tap) { return nil }
            var entry = entry
            entry.tapURL = taps[tap]
            return entry
        }
        skipped += all.count - entries.count
    }

    private static func withoutOfficialTap(_ name: String) -> String {
        for prefix in ["homebrew/core/", "homebrew/cask/"] where name.hasPrefix(prefix) {
            return String(name.dropFirst(prefix.count))
        }
        return name
    }

    /// Une vraie liste fait quelques kilo-octets : un gros fichier n'en est pas une.
    static func read(_ url: URL) throws -> AppList {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = 1 << 20
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit, let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return AppList(text)
    }
}

/// Une app ou une formule de la liste qui manque sur ce Mac.
struct AppListItem: Identifiable, Hashable, Sendable {
    enum State: Sendable {
        case available
        /// Homebrew ne connaît pas (ou plus) ce nom.
        case unknown
        /// Homebrew ne l'installe plus.
        case disabled
        /// L'app est là, installée sans Homebrew : elle se confie, elle ne s'installe pas.
        case handover
    }

    var id: String { entry.id }
    let entry: AppListEntry
    var title: String
    var desc: String
    var homepage: String?
    var needsAdmin = false
    var state: State = .available

    var isThirdParty: Bool { entry.tap != nil }
    var canInstall: Bool { state == .available }
}

/// Ce que donne la lecture d'une liste sur ce Mac.
struct AppListComparison: Sendable {
    let missing: [AppListItem]
    let installed: Int
    let skipped: Int

    /// Cochés d'avance. Un dépôt tiers n'est pas vérifié par Homebrew : à la personne de le cocher.
    var suggested: Set<String> { Set(missing.filter { $0.canInstall && !$0.isThirdParty }.map(\.id)) }
}

/// Ce que brew dit des paquets de la liste (`info --json=v2`).
private struct ListInfoJSON: Decodable {
    struct Formula: Decodable {
        struct Installed: Decodable {}
        let name: String
        let aliases: [String]?
        let oldnames: [String]?
        let desc: String?
        let homepage: String?
        let disabled: Bool?
        let installed: [Installed]?
    }
    struct Cask: Decodable {
        let token: String
        let old_tokens: [String]?
        let name: [String]?
        let desc: String?
        let homepage: String?
        let disabled: Bool?
        let installed: String?
        let artifacts: [ArtifactJSON]?
    }
    let formulae: [Formula]?
    let casks: [Cask]?
}

extension AppList {
    private struct Info {
        var title: String
        var desc: String
        var homepage: String?
        var disabled: Bool
        var installed: Bool
        var needsAdmin = false
    }

    /// Compare la liste à ce qui est installé, et demande à brew ce qu'il sait du reste (lecture seule).
    /// Renvoie nil si brew n'a pas répondu.
    /// - Parameter isByHand: le cask correspond à une app installée sans Homebrew.
    func compare(with packages: [BrewPackage], runner: BrewRunner,
                 isByHand: @Sendable (String) -> Bool) async -> AppListComparison? {
        let present = Set(packages.map(\.id))
        let missing = entries.filter { !present.contains($0.id) }
        // Un dépôt tiers absent de ce Mac n'a pas à être ajouté pour lire une description : celle de la liste suffit.
        let official = missing.filter { $0.tap == nil }
        async let formulae = Self.info(.formula, official.filter { $0.kind == .formula }.map(\.name), runner)
        async let casks = Self.info(.cask, official.filter { $0.kind == .cask }.map(\.name), runner)
        guard let f = await formulae, let c = await casks else { return nil }

        var items: [AppListItem] = []
        for entry in missing {
            var item = AppListItem(entry: entry, title: entry.name, desc: entry.desc)
            if let info = (entry.kind == .formula ? f : c)[entry.name] {
                if info.installed { continue }   // installé sous un autre nom (python → python@3.14)
                item.title = info.title
                item.desc = info.desc
                item.homepage = info.homepage
                item.needsAdmin = info.needsAdmin
                if info.disabled { item.state = .disabled }
            } else if entry.tap == nil {
                item.state = .unknown
            }
            if entry.kind == .cask, entry.tap == nil, item.canInstall, isByHand(entry.name) { item.state = .handover }
            items.append(item)
        }
        return AppListComparison(missing: items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending },
                                 installed: entries.count - items.count, skipped: skipped)
    }

    /// brew refuse toute la demande dès qu'un nom lui est inconnu, et ne cite que le premier : on l'écarte et on recommence.
    private static func info(_ kind: PackageKind, _ names: [String], _ runner: BrewRunner) async -> [String: Info]? {
        var names = names
        while !names.isEmpty {
            let r = await runner.run(["info", "--json=v2", kind.flag] + names, timeout: 120)
            if r.ok { return parse(r.stdout) }
            guard !r.timedOut, !Task.isCancelled, let unknown = unknownName(in: r.stderr, among: names) else { return nil }
            names.removeAll { $0 == unknown }
        }
        return [:]
    }

    static func unknownName(in error: String, among names: [String]) -> String? {
        for line in error.split(separator: "\n") where line.hasPrefix("Error:") {
            let quoted = line.split(whereSeparator: { $0 == "'" || $0 == "\"" }).dropFirst().first.map(String.init)
            if let quoted, names.contains(quoted) { return quoted }
            // Nom court, connu seulement d'un dépôt tiers déjà ajouté mais pas approuvé :
            // « Refusing to load formula auteur/depot/outil from untrusted tap auteur/depot. »
            let words = line.split(separator: " ")
            if words.dropFirst().prefix(3) == ["Refusing", "to", "load"], words.count > 5,
               let short = words[5].split(separator: "/").last.map(String.init), names.contains(short) { return short }
        }
        return nil
    }

    /// Clés : le nom du paquet, et ses autres noms.
    private static func parse(_ data: Data) -> [String: Info]? {
        guard let root = try? JSONDecoder().decode(ListInfoJSON.self, from: data) else { return nil }
        var result: [String: Info] = [:]
        for f in root.formulae ?? [] {
            let info = Info(title: f.name, desc: f.desc ?? "", homepage: f.homepage,
                            disabled: f.disabled ?? false, installed: !(f.installed ?? []).isEmpty)
            for name in (f.aliases ?? []) + (f.oldnames ?? []) where result[name] == nil { result[name] = info }
            result[f.name] = info
        }
        for c in root.casks ?? [] {
            let info = Info(title: c.name?.first ?? c.token, desc: c.desc ?? "", homepage: c.homepage,
                            disabled: c.disabled ?? false, installed: c.installed != nil,
                            needsAdmin: (c.artifacts ?? []).contains(where: \.needsAdmin))
            for name in c.old_tokens ?? [] where result[name] == nil { result[name] = info }
            result[c.token] = info
        }
        return result
    }
}
