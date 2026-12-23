import Foundation

/// `Brasseur --selftest --download-test` : vérifie le choix du prochain téléchargement en avance.
/// Quitte avec le code 1 si une vérification échoue.
enum DownloadAheadTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if !ok { failures += 1 }
        print("\(ok ? "ok    " : "ÉCHEC ") \(name)\(ok || detail().isEmpty ? "" : " : \(detail())")")
    }

    private static func package(_ name: String, _ latest: String = "2.0", kind: PackageKind = .cask) -> BrewPackage {
        BrewPackage(kind: kind, name: name, displayName: name, desc: "", homepage: nil, installedVersion: "1.0",
                    latestVersion: latest, outdated: true, greedyOnly: false, pinned: false, onRequest: true,
                    autoUpdates: false, needsAdmin: false, deprecated: false, appPaths: [])
    }

    private static func wait(_ end: Date) -> ReleaseWait { ReleaseWait(end: end, released: nil, remaining: "") }

    static func run() -> Bool {
        let now = Date(timeIntervalSince1970: 1_796_083_200)
        let a = package("a"), b = package("b"), c = package("c")
        func next(_ wanted: [BrewPackage], waits: [String: ReleaseWait] = [:], downloaded: [String: String] = [:],
                  retryAt: [String: Date] = [:], installing: Set<String> = [], upcoming: [String] = []) -> String? {
            DownloadAhead.next(among: wanted, waits: waits, downloaded: downloaded, retryAt: retryAt,
                               installing: installing, upcoming: upcoming, now: now)?.name
        }

        check("sans attente : téléchargée tout de suite", next([a]) == "a")
        check("attente de plus de 15 minutes : pas encore",
              next([a], waits: [a.id: wait(now + 16 * 60)]) == nil)
        check("attente de 15 minutes ou moins : téléchargée",
              next([a], waits: [a.id: wait(now + 15 * 60)]) == "a")
        check("déjà téléchargée dans cette version : rien à faire",
              next([a], downloaded: [a.id: "2.0"]) == nil)
        check("une version plus récente est sortie depuis : téléchargée à nouveau",
              next([a], downloaded: [a.id: "1.5"]) == "a")
        check("échec récent : pas de nouvel essai avant la date prévue",
              next([a], retryAt: [a.id: now + 60]) == nil && next([a], retryAt: [a.id: now - 60]) == "a")
        check("en cours d'installation : brew la télécharge lui-même",
              next([a, b], installing: [a.id]) == "b")
        check("la mise à jour en cours passe d'abord, dans son ordre",
              next([a, b, c], upcoming: [c.id, b.id]) == "c")
        check("dans la mise à jour en cours, une app déjà prête est sautée",
              next([a, b, c], downloaded: [c.id: "2.0"], upcoming: [c.id, b.id]) == "b")
        check("une formule est téléchargée comme une app",
              next([package("wget", kind: .formula)]) == "wget")
        print(failures == 0 ? "Téléchargement en avance : tout est bon." : "Téléchargement en avance : \(failures) échec(s).")
        return failures == 0
    }
}
