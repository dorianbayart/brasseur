import Foundation

/// `Brasseur --selftest --applist-test` : lecture d'une liste d'apps, puis comparaison avec ce Mac (n'installe rien).
extension SelfTest {
    static func appListTest(_ runner: BrewRunner) -> Bool {
        var failures = 0
        func check(_ what: String, _ ok: Bool) {
            print((ok ? "ok      " : "ÉCHEC   ") + what)
            if !ok { failures += 1 }
        }

        let list = AppList("""
        tap "auteur/depot", "https://example.com/depot.git"
        tap "louche/depot", "ext::sh -c id"
        # Web browser
        cask "firefox", args: { appdir: "/Applications" }
        brew 'wget', restart_service: :changed
          brew("jq")
        brew "homebrew/core/htop"
        cask "auteur/depot/app", trusted: true
        cask "louche/depot/autre"
        brew "--force"
        brew "x; rm -rf ~"
        brew "a/b"
        brew "#{`id`}"
        system "touch /tmp/brasseur"
        mas "Xcode", id: 497799835
        vscode "ms-python.python"
        cask "firefox"
        # brew "commentaire"
        """)
        check("noms lus", list.entries.map(\.fullName) == ["firefox", "wget", "jq", "htop", "auteur/depot/app"])
        check("types", list.entries.map(\.kind) == [.cask, .formula, .formula, .formula, .cask])
        check("description", list.entries.first?.desc == "Web browser" && list.entries.dropFirst().first?.desc == "")
        check("adresse du dépôt tiers", list.entries.last?.tapURL == "https://example.com/depot.git")
        check("7 lignes laissées de côté (\(list.skipped))", list.skipped == 7)
        check("liste vide", AppList("").entries.isEmpty)
        check("fins de ligne Windows", AppList("brew \"jq\"\r\ncask \"iina\"\r\n").entries.count == 2)
        check("majuscules, début de fichier, réglages", {
            let l = AppList("\u{FEFF}cask \"Firefox\"\ncask_args appdir: \"/Applications\"\nbrew \"Auteur/Depot/Outil\"")
            return l.entries.map(\.fullName) == ["firefox", "auteur/depot/outil"] && l.skipped == 0
        }())
        check("nom connu d'un dépôt pas approuvé", AppList.unknownName(
            in: "Error: Refusing to load formula auteur/depot/outil from untrusted tap auteur/depot.\nRun `brew trust`", among: ["jq", "outil"]) == "outil")
        check("nom inconnu, cask", AppList.unknownName(
            in: "Error: Cask 'nexiste' is unavailable: No Cask with this name exists.", among: ["iina", "nexiste"]) == "nexiste")
        check("nom inconnu, formule", AppList.unknownName(
            in: "Error: No available formula with the name \"nexiste\". Did you mean nexus?", among: ["nexiste"]) == "nexiste")

        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var exported: AppList?
        nonisolated(unsafe) var same: AppListComparison?
        nonisolated(unsafe) var other: AppListComparison?
        Task.detached {
            let info = await runner.run(["info", "--json=v2", "--installed"], timeout: 180)
            let packages = (try? BrewParser.packages(info: info.stdout, outdated: nil, services: nil)) ?? []
            let dump = await runner.run(["bundle", "dump", "--file=-", "--tap", "--formula", "--cask", "--no-restart"], timeout: 120)
            exported = AppList(dump.stdoutString)
            same = await exported?.compare(with: packages, runner: runner) { _ in false }
            other = await AppList("""
            cask "brasseur-nexiste-pas"
            cask "brasseur-nexiste-pas-non-plus"
            cask "zotero"
            cask "virtualbox"
            brew "brasseur-nexiste-pas"
            brew "cowsay"
            brew "auteur/depot/outil"
            """).compare(with: packages.filter { !["zotero", "virtualbox", "cowsay"].contains($0.name) }, runner: runner) { $0 == "zotero" }
            done.signal()
        }
        done.wait()
        check("export : \(exported?.entries.count ?? 0) paquets, rien de côté", !(exported?.entries.isEmpty ?? true) && exported?.skipped == 0)
        check("rien ne manque sur le Mac exporté (\(same?.missing.map(\.id).joined(separator: ", ") ?? "pas de réponse"))",
              same?.missing.isEmpty == true)
        for item in other?.missing ?? [] {
            print("        \(item.id) « \(item.title) » \(item.state)\(item.needsAdmin ? " admin" : "")\(item.isThirdParty ? " tiers" : "")")
        }
        check("noms inconnus", other?.missing.filter { $0.state == .unknown }.count == 3)
        check("app à confier", other?.missing.first { $0.entry.name == "zotero" }?.state == .handover)
        check("mot de passe annoncé", other?.missing.first { $0.entry.name == "virtualbox" }?.needsAdmin == true)
        print(failures == 0 ? "Tout est bon." : "\(failures) échec(s)")
        return failures == 0
    }
}
