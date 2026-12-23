import Foundation

// Téléchargement en avance : le choix du prochain paquet, sans réseau, sans brew et sans horloge.
// Vérifié par `Brasseur --selftest --download-test`.

enum DownloadAhead {
    /// Une app qui attend la fin du délai est téléchargée dans les 15 dernières minutes de son attente :
    /// assez tôt pour être prête, assez tard pour qu'une version infectée ait été repérée.
    static let lead: TimeInterval = 15 * 60

    /// Le prochain paquet à télécharger, ou nil s'il n'y a rien à faire.
    /// - Parameters:
    ///   - wanted: les paquets en retard, ni ignorés ni épinglés.
    ///   - downloaded: version déjà téléchargée, par paquet.
    ///   - installing: paquets que brew installe en ce moment (il les télécharge lui-même).
    ///   - upcoming: paquets de la mise à jour en cours, dans l'ordre où ils seront installés : ils passent en premier.
    static func next(among wanted: [BrewPackage], waits: [String: ReleaseWait], downloaded: [String: String],
                     retryAt: [String: Date], installing: Set<String>, upcoming: [String], now: Date) -> BrewPackage? {
        let ready = wanted.filter { p in
            guard downloaded[p.id] != p.latestVersion, !installing.contains(p.id),
                  now >= retryAt[p.id] ?? .distantPast else { return false }
            guard let wait = waits[p.id] else { return true }
            return wait.end.timeIntervalSince(now) <= lead
        }
        for id in upcoming { if let p = ready.first(where: { $0.id == id }) { return p } }
        return ready.first
    }
}
