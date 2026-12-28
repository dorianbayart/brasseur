import Foundation

/// `Brasseur --selftest --links-test` : vérifie quelles formules attendent pour ne pas en casser une autre, sans brew.
/// Les versions et les numéros de compatibilité de node et de simdjson sont ceux de Homebrew, fin 2026.
/// Quitte avec le code 1 si une vérification échoue.
enum LinkedUpgradesTest {
    private struct Formula {
        let name: String
        var compatibility: Int?
        /// Dépendances de la version installée, avec le numéro noté quand elle a été compilée.
        var deps: [(String, Int?)] = []
        var nextDeps: [String] = []
        var outdated = true
    }

    /// Passe par le JSON de `brew info`, pour vérifier aussi sa lecture.
    private static func packages(_ formulae: [Formula]) -> [BrewPackage] {
        let items: [[String: Any]] = formulae.map { f in
            var item: [String: Any] = [
                "name": f.name.split(separator: "/").last.map(String.init) ?? f.name, "full_name": f.name, "outdated": f.outdated,
                "versions": ["stable": "2.0"], "dependencies": f.nextDeps,
                "installed": [["version": "1.0", "runtime_dependencies": f.deps.map { name, number in
                    var dep: [String: Any] = ["full_name": name]
                    if let number { dep["compatibility_version"] = number }
                    return dep
                }] as [String: Any]],
            ]
            if let number = f.compatibility { item["compatibility_version"] = number }
            return item
        }
        let data = try! JSONSerialization.data(withJSONObject: ["formulae": items])
        return try! BrewParser.packages(info: data, outdated: nil, services: nil)
    }

    /// « entrenous<node simdjson<node » : qui attend, et à cause de qui.
    private static func waiting(_ formulae: [Formula], staying: String...) -> String {
        let outdated = packages(formulae).filter(\.outdated)
        return LinkedUpgrades.waiting(among: outdated, staying: Set(staying.map { BrewPackage.makeID(.formula, $0) }))
            .map { "\($0.key.dropFirst("formula:".count))<\($0.value.name)" }.sorted().joined(separator: " ")
    }

    private static func companions(_ formulae: [Formula], of chosen: String) -> String {
        LinkedUpgrades.companions(of: [BrewPackage.makeID(.formula, chosen)], among: packages(formulae).filter(\.outdated))
            .map { String($0.dropFirst("formula:".count)) }.sorted().joined(separator: " ")
    }

    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ got: String, _ expected: String) {
            if got != expected { failures += 1 }
            print("\(got == expected ? "ok    " : "ÉCHEC ") \(name)\(got == expected ? "" : " : « \(got) » au lieu de « \(expected) »")")
        }
        func node(_ simdjson: Int?) -> Formula { Formula(name: "node", compatibility: 1, deps: [("simdjson", simdjson)]) }

        // simdjson : numéro avec lequel node a été compilé, puis celui de la nouvelle version.
        for (version, from, to, waits) in [("5.0.7 → 5.1.0", 1, 2, true), ("5.1.0 → 5.1.1", 2, 2, false), ("5.1.1 → 5.2.0", 2, 3, true),
                                           ("5.2.0 → 5.3.0", 3, 4, true), ("5.3.0 → 5.4.0", 4, 5, true), ("5.4.0 → 5.4.1", 5, 5, false),
                                           ("5.4.1 → 5.5.0", 5, 6, true), ("5.5.0 → 5.6.0", 6, 7, true)] {
            check("node reste, simdjson \(version) : \(waits ? "attend" : "se met à jour")",
                  waiting([node(from), Formula(name: "simdjson", compatibility: to)], staying: "node"), waits ? "simdjson<node" : "")
        }
        let simdjson = Formula(name: "simdjson", compatibility: 7)
        check("rien ne reste : rien n'attend", waiting([node(6), simdjson]), "")
        check("pas de numéro noté dans node : simdjson attend", waiting([node(nil), simdjson], staying: "node"), "simdjson<node")
        check("simdjson n'a plus de numéro : il attend",
              waiting([node(6), Formula(name: "simdjson")], staying: "node"), "simdjson<node")

        let entrenous = Formula(name: "dorianbayart/tap/entrenous", deps: [("node", 1), ("simdjson", 6), ("fmt", 1)])
        check("ce qui dépend de simdjson attend aussi, et retient ses autres dépendances",
              waiting([node(6), simdjson, entrenous, Formula(name: "fmt", compatibility: 2), Formula(name: "wget")], staying: "node"),
              "entrenous<node fmt<node simdjson<node")
        check("déjà à jour, il n'attend rien et ne retient rien",
              waiting([node(6), simdjson, Formula(name: "autre", deps: [("simdjson", 6), ("fmt", 1)], outdated: false),
                       Formula(name: "fmt", compatibility: 2)], staying: "node"), "simdjson<node")
        check("dépend de node : brew mettrait node à jour, il attend même si les numéros sont les mêmes",
              waiting([node(7), simdjson, Formula(name: "outil", deps: [("node", 1)])], staying: "node"), "outil<node")
        check("la nouvelle version seulement dépend de simdjson : elle attend",
              waiting([node(6), simdjson, Formula(name: "outil", nextDeps: ["simdjson"])], staying: "node"), "outil<node simdjson<node")
        check("simdjson reste : node attend", waiting([node(6), simdjson], staying: "simdjson"), "node<simdjson")
        check("dépendances en boucle : le calcul se termine",
              waiting([Formula(name: "a", deps: [("b", nil)]), Formula(name: "b", deps: [("a", nil)])], staying: "a"), "b<a")
        check("nom avec le tap",
              waiting([Formula(name: "x/tap/outil", deps: [("x/tap/lib", 1)]), Formula(name: "x/tap/lib", compatibility: 2)], staying: "outil"), "lib<outil")

        check("simdjson choisi seul : node vient avec", companions([node(6), simdjson], of: "simdjson"), "node")
        check("simdjson compatible choisi seul : node ne vient pas", companions([node(7), simdjson], of: "simdjson"), "")
        check("node choisi seul : simdjson vient avec, et ce qu'il casserait",
              companions([node(6), simdjson, Formula(name: "autre", deps: [("simdjson", 6)]), Formula(name: "wget")], of: "node"), "autre simdjson")

        func risks(_ formulae: [Formula]) -> String {
            LinkedUpgrades.breakages(of: ["formula:node"], updating: ["formula:simdjson"], among: packages(formulae).filter(\.outdated))
                .map { "\($0.dependency.name) casse \($0.formula.name), \($0.compatibility)" }.joined(separator: " ; ")
        }
        check("avertissement : numéros différents", risks([node(6), simdjson]), "simdjson casse node, " + tr("compatibilité %d → %d", 6, 7))
        check("avertissement : numéro absent", risks([node(nil), simdjson]), "simdjson casse node, " + tr("compatibilité inconnue"))
        check("mêmes numéros : pas d'avertissement", risks([node(7), simdjson]), "")

        // Tout est en retard et tout est lié : le calcul est refait à chaque changement, il doit rester invisible.
        let many = (0..<300).map { i in Formula(name: "f\(i)", deps: (0..<i).suffix(60).map { ("f\($0)", nil) }) }
        let list = packages(many)
        let start = Date()
        let count = LinkedUpgrades.waiting(among: list, staying: ["formula:f150"]).count
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        check("300 formules liées : toutes attendent", "\(count)", "299")
        print("       en \(ms) ms")
        print(failures == 0 ? "Formules liées : tout est bon." : "Formules liées : \(failures) échec(s).")
        return failures == 0
    }
}
