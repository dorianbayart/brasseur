import CryptoKit
import Foundation

/// Ce qui est déjà téléchargé du fichier en cours.
struct DownloadState: Equatable, Sendable {
    var received: Int64
    /// Taille du fichier, ou nil si le serveur ne la donne pas.
    var total: Int64?

    /// Part téléchargée, de 0 à 1.
    var fraction: Double? {
        guard let total, total > 0, received <= total else { return nil }
        return Double(received) / Double(total)
    }

    /// « 84,3 Mo sur 162,1 Mo », ou « 84,3 Mo » quand la taille est inconnue.
    var text: String {
        guard fraction != nil, let total else { return Self.size(received) }
        return tr("%@ sur %@", Self.size(received), Self.size(total))
    }

    /// « 52 % »
    var percent: String? {
        fraction.map { $0.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down).locale(L10n.locale)) }
    }

    private static func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(L10n.locale))
    }
}

/// Repère dans ce que brew écrit le début et la fin de chaque téléchargement.
/// Vérifié par `Brasseur --selftest --progress-test`.
struct DownloadLines: Sendable {
    enum Event: Equatable {
        /// - url: adresse téléchargée ; cacheURL: celle dont brew tire le nom du fichier dans son cache.
        case started(url: String, cacheURL: String)
        case ended
    }

    private var cacheURL: String?
    private var usesMirror = false

    /// Adresse d'une ligne « ==> Downloading https://… ». « ==> Downloading from … » n'est que la suite d'une redirection.
    static func url(in line: String) -> String? {
        let prefix = "==> Downloading http"
        guard line.hasPrefix(prefix) else { return nil }
        return "http" + line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }

    static func isEnd(_ line: String) -> Bool {
        line.hasPrefix("Downloaded to: ") || line.hasPrefix("Already downloaded: ")
    }

    mutating func read(_ line: String) -> Event? {
        if let url = Self.url(in: line) {
            // Un miroir remplit le fichier nommé d'après la première adresse.
            let source = usesMirror ? cacheURL ?? url : url
            cacheURL = source
            usesMirror = false
            return .started(url: url, cacheURL: source)
        }
        if line.hasPrefix("Trying a mirror") { usesMirror = true; return .ended }
        return Self.isEnd(line) || line.hasPrefix("Error") ? .ended : nil
    }

    /// Début du nom que brew donne au fichier dans son cache.
    static func cachePrefix(_ url: String) -> String {
        SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Suit le téléchargement en cours. brew n'écrit aucun pourcentage hors d'un terminal : on regarde grossir
/// son fichier « .incomplete », et on demande une fois sa taille au serveur.
/// À part d'AppModel : une valeur publiée chaque seconde redessinerait toute la fenêtre.
@MainActor
final class DownloadMeter: ObservableObject {
    static let shared = DownloadMeter()

    @Published private(set) var state: DownloadState?

    private var lines = DownloadLines()
    private var watch: Task<Void, Never>?
    private var folder: URL?

    private init() {}

    func read(_ line: String, runner: BrewRunner) {
        switch lines.read(line) {
        case .started(let url, let cacheURL):
            end()
            watch = Task { await self.follow(url: url, cacheURL: cacheURL, runner: runner) }
        case .ended: end()
        case nil: break
        }
    }

    /// Fin de l'opération : plus rien ne se télécharge.
    func stop() {
        end()
        lines = DownloadLines()
    }

    private func end() {
        watch?.cancel()
        watch = nil
        if state != nil { state = nil }
    }

    private func follow(url: String, cacheURL: String, runner: BrewRunner) async {
        guard let folder = await downloadsFolder(runner) else { return }
        let prefix = DownloadLines.cachePrefix(cacheURL)
        var file: String?
        var sizeRequest: Task<Int64?, Never>?
        var total: Int64?
        defer { sizeRequest?.cancel() }
        while !Task.isCancelled {
            if file == nil {
                file = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
                    .first { $0.hasPrefix(prefix) && $0.hasSuffix(".incomplete") }
            }
            if let file, let received = Self.size(of: folder.appendingPathComponent(file)) {
                // Seulement si le téléchargement dure : les petits fichiers sont finis avant.
                if sizeRequest == nil {
                    sizeRequest = Task {
                        let size = await Self.remoteSize(url)
                        if !Task.isCancelled { total = size }
                        return size
                    }
                }
                let new = DownloadState(received: received, total: total)
                if new != state { state = new }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Dossier où brew télécharge, demandé une seule fois : HOMEBREW_CACHE peut le déplacer.
    private func downloadsFolder(_ runner: BrewRunner) async -> URL? {
        if let folder { return folder }
        let r = await runner.run(["--cache"], timeout: 30)
        let path = r.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.ok, !path.isEmpty else { return nil }
        folder = URL(fileURLWithPath: path).appendingPathComponent("downloads")
        return folder
    }

    private nonisolated static func size(of file: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    /// Taille annoncée par le serveur, sans télécharger le fichier.
    private nonisolated static func remoteSize(_ address: String) async -> Int64? {
        guard let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")   // sinon, taille du fichier compressé
        // Jeton public que brew envoie lui aussi : ghcr.io refuse les demandes sans jeton.
        if url.host == "ghcr.io" { request.setValue("Bearer QQ==", forHTTPHeaderField: "Authorization") }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              // Une page web à la place du fichier : sa taille ne dit rien.
              http.mimeType != "text/html", http.expectedContentLength > 0 else { return nil }
        return http.expectedContentLength
    }
}
