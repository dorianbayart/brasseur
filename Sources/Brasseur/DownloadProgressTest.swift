import Foundation

/// `Brasseur --selftest --progress-test` : vérifie la lecture des téléchargements dans ce que brew écrit.
/// Quitte avec le code 1 si une vérification échoue.
enum DownloadProgressTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool) {
        if !ok { failures += 1 }
        print("\(ok ? "ok    " : "ÉCHEC ") \(name)")
    }

    private static func package(_ name: String, _ kind: PackageKind, _ url: String) -> BrewPackage {
        BrewPackage(kind: kind, name: name, displayName: name, desc: "", homepage: nil, installedVersion: "1.0",
                    latestVersion: "2.0", outdated: true, greedyOnly: false, pinned: false, onRequest: true,
                    autoUpdates: false, needsAdmin: false, deprecated: false, appPaths: [], downloadURLs: [url])
    }

    static func run() -> Bool {
        let a = "https://exemple.org/a.dmg", b = "https://exemple.org/b.dmg"

        var lines = DownloadLines()
        check("début d'un téléchargement", lines.read("==> Downloading \(a)") == .started(url: a, cacheURL: a))
        check("une redirection ne change rien", lines.read("==> Downloading from https://cdn.exemple.org/x") == nil)
        check("« Fetching downloads » peut arriver au milieu", lines.read("==> Fetching downloads for: a") == nil)
        check("fin d'un téléchargement", lines.read("Downloaded to: /tmp/x--a.dmg") == .ended)
        check("les données de Homebrew ne sont pas un paquet", lines.read("==> Downloading Homebrew API data") == nil)
        _ = lines.read("==> Downloading \(a)")
        _ = lines.read("Trying a mirror...")
        check("un miroir remplit le fichier de la première adresse",
              lines.read("==> Downloading \(b)") == .started(url: b, cacheURL: a))
        check("nom du fichier dans le cache de brew", DownloadLines.cachePrefix(
            "https://download-installer.cdn.mozilla.net/pub/firefox/releases/162.0.2/mac/fr/Firefox%20162.0.2.dmg")
            == "c864e9cc15ed0a613a45d4d68aae26c94d824862c152c8cb489b1cf48754fdde")

        check("part téléchargée", DownloadState(received: 50, total: 200).fraction == 0.25)
        check("taille inconnue : pas de pourcentage", DownloadState(received: 50, total: nil).percent == nil)
        check("taille annoncée trop petite : ignorée", DownloadState(received: 50, total: 10).fraction == nil)

        var progress = UpgradeProgress([package("a", .cask, a), package("b", .cask, b)])
        check("au départ, le premier paquet", progress.current?.name == "a" && progress.position == 1)
        progress.read("==> Downloading \(a)")
        check("a se télécharge", progress.downloadingID == "cask:a")
        let unknown = progress.fraction(), start = progress.fraction(download: 0)
        let half = progress.fraction(download: 0.5), full = progress.fraction(download: 1)
        check("l'avancement suit le fichier, sans jamais reculer", unknown == start && start < half && half < full)
        progress.read("Downloaded to: /tmp/x--a.dmg")
        check("fichier fini : l'avancement ne recule pas", progress.fraction() >= full)
        progress.read("==> Downloading \(b)")
        check("puis b, 2 sur 2", progress.current?.name == "b" && progress.position == 2)
        progress.read("Downloaded to: /tmp/x--b.dmg")
        progress.read("==> Upgrading a")
        check("puis a s'installe, 1 sur 2", progress.current?.name == "a" && progress.position == 1
              && progress.downloadingID == nil && progress.step("cask:b") == .downloaded)

        progress = UpgradeProgress([package("a", .cask, a), package("b", .cask, b)])
        progress.read("==> Downloading \(b)")
        check("a déjà en cache : la carte montre b", progress.current?.name == "b")
        progress.read("==> Downloading https://exemple.org/dependance.tar.gz")
        check("le fichier d'une dépendance n'est à aucun paquet", progress.downloadingID == nil)

        print(failures == 0 ? "Avancement des téléchargements : tout est bon." : "Avancement des téléchargements : \(failures) échec(s).")
        return failures == 0
    }
}
