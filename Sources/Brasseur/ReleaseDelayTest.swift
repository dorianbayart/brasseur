import Foundation

/// `Brasseur --selftest --delay-test` : vérifie le calcul du délai avant la mise à jour des apps, sans réseau ni brew.
/// Quitte avec le code 1 si une vérification échoue.
enum ReleaseDelayTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        if !ok { failures += 1 }
        print("\(ok ? "ok    " : "ÉCHEC ") \(name)\(ok || detail().isEmpty ? "" : " : \(detail())")")
    }

    /// Jour du mois de décembre 2026, à une heure donnée (UTC).
    private static func day(_ day: Double, _ hour: Double = 10) -> Date {
        Date(timeIntervalSince1970: 1_796_083_200 + (day - 1) * 86400 + hour * 3600)
    }

    private static func cask(_ latest: String, from installed: String, name: String = "app") -> BrewPackage {
        BrewPackage(kind: .cask, name: name, displayName: name, desc: "", homepage: nil, installedVersion: installed,
                    latestVersion: latest, outdated: true, greedyOnly: false, pinned: false, onRequest: true,
                    autoUpdates: false, needsAdmin: false, deprecated: false, appPaths: [])
    }

    private static func history(_ titles: [(String, Date)]) -> ReleaseHistory {
        ReleaseHistory(entries: titles.map { .init(version: ReleaseHistory.version(inTitle: $0.0), date: $0.1) })
    }

    static func run() -> Bool {
        series()
        titles()
        records()
        feeds()
        print(failures == 0 ? "Délai : tout est bon." : "Délai : \(failures) échec(s).")
        return failures == 0
    }

    /// Suit une app jour après jour, comme Brasseur : renvoie les versions installées et quand.
    private static func simulate(_ releases: [Date], delay: ReleaseDelay, until end: Date) -> [(version: Int, date: Date)] {
        var installed = -1, result: [(Int, Date)] = [], now = releases[0]
        while now <= end {
            if let latest = releases.lastIndex(where: { $0 <= now }), latest > installed,
               let wait = delay.end(of: releases[(installed + 1)...latest].reversed()), wait.date <= now {
                installed = latest
                result.append((latest + 1, now))
            }
            now += 600
        }
        return result
    }

    private static func series() {
        let daily = (1...20).map { day(Double($0)) }
        let first = simulate(daily, delay: .threeDays, until: day(17))
        check("une version par jour, 3 jours : la 8 le jour 8, puis la 16 le jour 16",
              first.map(\.version) == [8, 16] && first.map(\.date) == [day(8), day(16)], "\(first)")

        let weekly = [day(1), day(8), day(15)]
        let each = simulate(weekly, delay: .threeDays, until: day(25))
        check("une version par semaine : chacune attend 3 jours",
              each.map(\.version) == [1, 2, 3] && each.map(\.date) == weekly.map { $0 + 3 * 86400 }, "\(each)")

        let off = ReleaseDelay.threeDays.end(of: [day(17, 5), day(7)])
        check("Mac éteint, versions d'il y a 5 heures et 10 jours : la dernière attend 3 jours", off?.date == day(20, 5))
        check("Mac éteint, une seule version d'il y a 10 jours : tout de suite", ReleaseDelay.threeDays.end(of: [day(7)])!.date < day(17))

        let code = ReleaseDelay.threeDays.end(of: [day(9, 15), day(8, 20)])
        check("VS Code, versions du 8 et du 9 : le 12", code?.date == day(12, 15))

        // L'app est utilisée à chaque fin d'attente : seule la règle des 7 jours peut la débloquer.
        let exact = ReleaseDelay.day.end(of: (1...8).reversed().map { day(Double($0)) })
        check("24 h, une version toutes les 24 h pile : débloquée après 7 jours", exact?.date == day(8))
        let late = ReleaseDelay.day.end(of: (0...7).reversed().map { day(1) + Double($0) * (86400 + 120) })
        check("24 h, une version toutes les 24 h et 2 minutes : débloquée aussi", late?.date == day(8))
        check("une version toutes les 30 h : la série s'arrête", ReleaseDelay.day.end(of: [day(3), day(1, 28)])?.date == day(4))
        check("aucune date : pas de fin", ReleaseDelay.day.end(of: []) == nil)
    }

    private static func titles() {
        let expected: [(String, String?)] = [
            ("vlc 3.0.24", "3.0.24"), ("vlc: quit before uninstall", nil), ("telegram 13.5.0,283726", "13.5.0,283726"),
            ("grok-build-app 3.32.24 (rename from cursor)", "3.32.24"), ("temurin 27 (arm only)", "27"),
            ("Add missing `zap` stanzas (c-d)", nil), ("Update Casks/d/docker-desktop.rb", nil), ("", nil),
            ("thunderbird@esr 153.9.0esr", "153.9.0esr"), ("raycast Update `zap` stanza", nil),
        ]
        for (title, version) in expected {
            let found = ReleaseHistory.version(inTitle: title)
            check("titre « \(title) »", found == version, found ?? "nil")
        }

        let vlc = history([("vlc: quit before uninstall", day(22, 15)), ("vlc 3.0.24", day(22, 14)), ("vlc 3.0.23", day(2))])
        check("un commit plus récent n'est pas la sortie", vlc.releases(latest: "3.0.24", installed: "3.0.23").dates == [day(22, 14)])

        let docker = history([("docker-desktop 4.103.0", day(15)), ("docker-desktop 4.102.0", day(8)), ("docker-desktop 4.101.0", day(1))])
        check("Docker : le titre s'arrête à la virgule, la version installée est exclue",
              docker.releases(latest: "4.103.0,249122", installed: "4.101.0,247714").dates == [day(15), day(8)])

        let telegram = history([("telegram 13.5.0,283726", day(9, 15)), ("telegram 13.5.0,283722", day(9, 11)), ("telegram 13.5.0", day(9, 0))])
        check("Telegram : seul le numéro après la virgule change",
              telegram.releases(latest: "13.5.0,283726", installed: "13.5.0,283722").dates == [day(9, 15)])

        let silent = history([("app: new build", day(9)), ("app 1.0", day(1))])
        check("changement après la virgule sans titre : date inconnue, pas celle de l'ancienne version",
              silent.releases(latest: "1.0,2", installed: "1.0,1").dates.isEmpty)

        let raycast = history([("raycast 2.15.0.0", day(2)), ("raycast 1.104.39 (Ventura-Sequoia)", day(1, 20)), ("raycast 2.14.0.0", day(1))])
        check("Raycast : l'autre lignée ne compte pas",
              raycast.releases(latest: "2.15.0.0", installed: "2.13.0.0").dates == [day(2), day(1)]
              && raycast.releases(latest: "1.104.39", installed: "1.104.38").dates == [day(1, 20)])
    }

    private static func records() {
        let a = "cask:app", delay = ReleaseDelay.threeDays
        var records = ReleaseRecords()
        records.track([cask("2", from: "1")], now: day(10))
        check("date pas encore connue : attente depuis la détection", records.waits(delay: delay, now: day(10))[a]?.end == day(13))
        check("une demande par version", records[a]?.published == nil)
        check("24 h au lieu de 3 jours pendant l'attente", records.waits(delay: .day, now: day(10))[a]?.end == day(11))
        check("« Non » : plus rien n'attend", records.waits(delay: .none, now: day(10)).isEmpty)

        records.read(history([("app 2", day(1))]), for: cask("2", from: "1"))
        check("sortie il y a 9 jours : installée tout de suite", records.waits(delay: delay, now: day(10)).isEmpty)

        records.track([cask("3", from: "1")], now: day(11))
        records.read(history([("app 2", day(1))]), for: cask("2", from: "1"))
        check("nouvelle version : elle attend à son tour, sa date est à demander",
              records.waits(delay: delay, now: day(11))[a]?.end == day(14) && records[a]?.published == nil)

        // Historique illisible : les détections font la série, et la règle des 7 jours s'applique aussi.
        var unknown = ReleaseRecords()
        for n in 2...9 {
            unknown.track([cask("\(n)", from: "1")], now: day(Double(n)))
            unknown.read(ReleaseHistory(entries: []), for: cask("\(n)", from: "1"))
        }
        check("sans date de sortie, une version par jour : débloquée après 7 jours",
              unknown.waits(delay: delay, now: day(9)).isEmpty && unknown.isCutShort(a, delay: delay, now: day(9)))

        var bound = ReleaseRecords()
        bound.track([cask("2.8,2", from: "2.8")], now: day(10))
        bound.read(history([("app: simplify", day(2)), ("app 2.8", day(1))]), for: cask("2.8,2", from: "2.8"))
        check("version absente des titres : sortie au plus tard au dernier changement du cask", bound.waits(delay: delay, now: day(10)).isEmpty)

        var latest = ReleaseRecords()
        for n in 1...3 { latest.track([cask("latest", from: "latest")], now: day(Double(n))) }
        latest.read(history([("app: zap", day(1))]), for: cask("latest", from: "latest"))
        check("version :latest : une seule attente, depuis la détection", latest.waits(delay: delay, now: day(3))[a]?.end == day(4))

        var early = ReleaseRecords()
        early.track([cask("2", from: "1")], now: day(1))
        early.read(history([("app 2", day(20))]), for: cask("2", from: "1"))
        for now in [day(1), day(1, 11), day(2)] { early.track([cask("2", from: "1")], now: now) }
        check("horloge en retard de 19 jours : jamais plus d'un délai, et la fin ne recule pas",
              early.waits(delay: delay, now: day(2))[a]?.end == day(4))

        // Un commit antidaté, ou préparé des jours avant d'être publié.
        var dated = ReleaseRecords()
        dated.track([], checked: day(9), now: day(9))
        dated.track([cask("2", from: "1")], checked: day(10), now: day(10))
        dated.read(history([("app 2", day(1))]), for: cask("2", from: "1"))
        check("date plus ancienne que la recherche précédente : attente depuis cette recherche",
              dated.waits(delay: delay, now: day(10))[a]?.end == day(12))
        dated.track([cask("3", from: "1")], checked: day(11), now: day(11))
        dated.read(history([("app 3", day(4)), ("app 2", day(3)), ("app 1.5", day(2))]), for: cask("3", from: "1"))
        check("série antidatée : la règle des 7 jours ne s'applique pas", dated.waits(delay: delay, now: day(11))[a]?.end == day(13))

        var kept = ReleaseRecords()
        kept.track([cask("2", from: "1")], now: day(1))
        kept.track([], complete: false, now: day(2))
        kept.track([cask("2", from: "1")], now: day(3))
        check("liste incomplète : l'attente ne repart pas de zéro", kept.waits(delay: delay, now: day(3))[a]?.end == day(4))

        func selfUpdating(_ latest: String, at version: String) -> BrewPackage {
            var p = cask(latest, from: "1")
            p.bundleVersion = version
            return p
        }
        let daily = history((1...10).reversed().map { ("app \($0)", day(Double($0))) })
        var alone = ReleaseRecords()
        alone.track([selfUpdating("10", at: "9")], now: day(10))
        alone.read(daily, for: selfUpdating("10", at: "9"))
        check("app déjà passée seule à la version d'hier : la nouvelle attend", alone.waits(delay: delay, now: day(10))[a]?.end == day(13))
        alone.track([selfUpdating("10", at: "9.5")], now: day(11))
        check("elle se met encore à jour seule pendant l'attente : même fin, dates à relire",
              alone.waits(delay: delay, now: day(11))[a]?.end == day(13) && alone[a]?.published == nil)
        check("version de l'app d'un autre format : celle de brew compte", selfUpdating("1.2", at: "120").actualVersion == "1")

        records.track([], now: day(12))
        check("app à jour : oubliée", records == ReleaseRecords())
        let saved = try? JSONDecoder().decode(ReleaseRecords.self, from: JSONEncoder().encode(bound))
        check("relu depuis le disque", saved == bound)

        let texts: [(Double, String)] = [(71.9, tr("dans %d jours", 3)), (49, tr("dans %d jours", 2)), (25, tr("dans %d jour", 1)),
                                         (23.7, tr("dans %d jour", 1)), (5.2, tr("dans %d h", 6)), (0.1, trn(1, "dans %d h", "dans %d h"))]
        for (hours, text) in texts {
            let found = ReleaseRecords.remaining(hours * 3600)
            check("\(hours) h : « \(text) »", found == text, found)
        }
    }

    private static func feeds() {
        let atom = """
        <?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"><title>Recent</title>
        <entry><id>tag:github.com,2008:Grit::Commit/17aa</id><title>\n  a &amp; b: fix\n</title><updated>2026-12-09T10:00:00Z</updated></entry>
        <entry><id>tag:github.com,2008:Grit::Commit/64bb</id><title>\n  app 2.0\n</title><updated>2026-12-08T10:00:00Z</updated></entry></feed>
        """
        let page = ReleaseDates.parse(atom: Data(atom.utf8))
        check("flux Atom", page?.entries == [.init(version: nil, date: day(9)), .init(version: "2.0", date: day(8))] && page?.lastCommit == "64bb")
        check("page d'erreur : flux illisible", ReleaseDates.parse(atom: Data("<html><body>Oops</body></html>".utf8)) == nil)

        let log = """
        @1796724000

        diff --git a/Casks/app.rb b/Casks/app.rb
        --- a/Casks/app.rb
        +++ b/Casks/app.rb
        @@ -2 +2 @@ cask "app" do
        -  version "1.0"
        +  version "1.1,7"
        """
        check("dépôt git d'un tap", ReleaseDates.parse(gitLog: log).entries == [.init(version: nil, date: day(8)), .init(version: "1.1,7", date: day(8))],
              "\(ReleaseDates.parse(gitLog: log).entries)")

        // Seul le numéro de build change, sur une autre ligne : la version écrite dans le fichier ne correspond pas.
        let build = "@1796724000\n+  build = \"2\"\n@1796205600\n+  version '2.0,#{build}'\n"
        var tap = ReleaseRecords()
        tap.track([cask("2.0,2", from: "2.0,1")], now: day(8))
        tap.read(ReleaseDates.parse(gitLog: build), for: cask("2.0,2", from: "2.0,1"))
        check("version construite dans le fichier : attente depuis le dernier changement",
              tap.waits(delay: .threeDays, now: day(8))["cask:app"]?.end == day(11))
    }
}
