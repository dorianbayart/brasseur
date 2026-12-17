import Foundation

/// Lit dans l'historique public d'un cask quand ses versions sont sorties.
/// Ni `brew outdated` ni l'API de Homebrew ne donnent cette date, et celle du fichier à télécharger
/// vient du serveur de l'éditeur : un pirate pourrait la truquer.
enum ReleaseDates {
    /// Pages de 20 changements lues au plus, pour une app qui sort plusieurs versions par jour.
    private static let maxPages = 5

    /// GitHub injoignable, ou trop de demandes : inutile d'essayer les autres apps.
    struct Unreachable: Error {}

    /// L'historique du cask, ou nil si celui-là n'a pas pu être lu : à redemander plus tard.
    static func history(of cask: BrewPackage, prefix: String, session: URLSession) async throws -> ReleaseHistory? {
        guard cask.latestVersion != "latest", let tap = cask.tap, let path = cask.sourcePath else { return ReleaseHistory(entries: []) }
        return tap == "homebrew/cask" ? try await officialHistory(path, cask: cask, session: session)
                                      : await Task.detached(priority: .background) { tapHistory(path, tap: tap, prefix: prefix) }.value
    }

    // MARK: Casks de Homebrew : le flux Atom du fichier sur GitHub

    private static func officialHistory(_ path: String, cask: BrewPackage, session: URLSession) async throws -> ReleaseHistory? {
        var history = ReleaseHistory(entries: [])
        var commit = "HEAD"
        for _ in 0..<maxPages {
            guard let file = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "https://github.com/Homebrew/homebrew-cask/commits/\(commit)/\(file).atom") else { return nil }
            let data: Data, response: URLResponse
            do {
                (data, response) = try await session.data(from: url)
            } catch let error as URLError where error.code == .timedOut {
                return nil
            } catch {
                throw Unreachable()
            }
            guard let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
            if status == 429 { throw Unreachable() }
            if status == 404 { return history }
            guard status == 200, let page = parse(atom: data) else { return nil }
            // La page suivante commence par le dernier commit de la précédente.
            history.entries += commit == "HEAD" ? page.entries : Array(page.entries.dropFirst())
            // Une page suffit, sauf si elle ne contient que des versions de moins de 7 jours, sans celle qui est installée.
            let found = history.releases(latest: cask.latestVersion, installed: cask.actualVersion)
            guard !found.dates.isEmpty, !found.reachesInstalled, page.entries.count > 1,
                  let oldest = history.entries.last?.date, oldest > Date().addingTimeInterval(-ReleaseDelay.limit),
                  let next = page.lastCommit else { break }
            commit = next
        }
        return history
    }

    static func parse(atom data: Data) -> (entries: [ReleaseHistory.Entry], lastCommit: String?)? {
        guard let document = try? XMLDocument(data: data), let root = document.rootElement(), root.localName == "feed" else { return nil }
        let dates = ISO8601DateFormatter()
        var entries: [ReleaseHistory.Entry] = []
        var lastCommit: String?
        for entry in root.elements(forName: "entry") {
            guard let title = entry.elements(forName: "title").first?.stringValue,
                  let date = entry.elements(forName: "updated").first?.stringValue.flatMap(dates.date) else { continue }
            entries.append(.init(version: ReleaseHistory.version(inTitle: title), date: date))
            // « tag:github.com,2008:Grit::Commit/170936ac… »
            lastCommit = entry.elements(forName: "id").first?.stringValue?.split(separator: "/").last
                .map(String.init).flatMap { $0.allSatisfy(\.isHexDigit) ? $0 : nil }
        }
        return (entries, lastCommit)
    }

    // MARK: Taps tiers : leur dépôt git, déjà sur le Mac

    /// Les titres de commit y sont libres : on lit les lignes `version "…"` ajoutées au fichier. Les autres changements
    /// comptent aussi : une version écrite autrement (« 2.0,#{build} ») est sortie au plus tard au dernier.
    private static func tapHistory(_ path: String, tap: String, prefix: String) -> ReleaseHistory {
        let parts = tap.split(separator: "/").map(String.init)
        // Le dépôt de Homebrew est dans son préfixe sur Apple silicon, et dans un sous-dossier sur Intel.
        guard parts.count == 2, let folder = ["\(prefix)/Library/Taps", "\(prefix)/Homebrew/Library/Taps"]
            .map({ "\($0)/\(parts[0])/homebrew-\(parts[1])" }).first(where: { FileManager.default.fileExists(atPath: $0 + "/.git") })
        else { return ReleaseHistory(entries: []) }
        let git = Process(), output = Pipe()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["-C", folder, "log", "-n", "100", "--format=@%ct", "--no-color", "--no-show-signature",
                         "--no-ext-diff", "--no-textconv", "-p", "-U0", "--", path]
        git.standardInput = FileHandle.nullDevice
        git.standardOutput = output
        git.standardError = FileHandle.nullDevice
        git.qualityOfService = .background
        guard (try? git.run()) != nil else { return ReleaseHistory(entries: []) }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        git.waitUntilExit()
        return parse(gitLog: text)
    }

    static func parse(gitLog text: String) -> ReleaseHistory {
        var entries: [ReleaseHistory.Entry] = []
        var date: Date?
        for line in text.split(separator: "\n") {
            if line.hasPrefix("@"), let seconds = TimeInterval(line.dropFirst()) {
                date = Date(timeIntervalSince1970: seconds)
                entries.append(.init(version: nil, date: date!))
            } else if let date, line.hasPrefix("+"), !line.hasPrefix("+++") {
                let code = line.dropFirst().trimmingCharacters(in: .whitespaces)
                guard code.hasPrefix("version \"") || code.hasPrefix("version '") else { continue }
                entries.append(.init(version: code.split(whereSeparator: { "\"'".contains($0) }).dropFirst().first.map(String.init), date: date))
            }
        }
        return ReleaseHistory(entries: entries)
    }
}
