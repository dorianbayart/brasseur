import Foundation

/// Les formules qu'il ne faut pas mettre à jour l'une sans l'autre. Brasseur laisse de côté une formule utilisée,
/// ignorée ou épinglée, et empêche brew de l'entraîner avec une autre : si une de ses bibliothèques change quand
/// même de version, elle ne démarre plus (« Library not loaded »). Garder l'ancienne version sur le disque n'y change
/// rien : les programmes passent par `opt/<formule>`, qui désigne toujours la nouvelle.
enum LinkedUpgrades {
    /// Les formules en retard qui doivent attendre, avec celle qui garde sa version et à cause de laquelle elles attendent.
    /// En partant de celles qui restent, jusqu'à ne plus rien trouver :
    /// - vers le bas : une dépendance attend si sa nouvelle version peut casser la formule qui reste ;
    /// - vers le haut : une formule attend si elle dépend d'une formule qui reste. Toujours, sans regarder les numéros
    ///   de compatibilité : pour l'installer, brew mettrait à jour toute dépendance trop ancienne.
    /// - Parameter staying: identifiants des formules en retard qui ne seront pas mises à jour.
    static func waiting(among outdated: [BrewPackage], staying: Set<String>) -> [String: BrewPackage] {
        guard !staying.isEmpty else { return [:] }
        let links = Links(outdated)
        var cause: [Int: Int] = [:]
        var toVisit = links.formulae.indices.filter { staying.contains(links.formulae[$0].id) }
        for index in toVisit { cause[index] = index }
        while let index = toVisit.popLast() {
            for other in links.dependencies[index].filter({ links.mayBreak(index, updating: $0) }) + links.dependents[index]
            where cause[other] == nil {
                cause[other] = cause[index]
                toVisit.append(other)
            }
        }
        var result: [String: BrewPackage] = [:]
        for (index, origin) in cause where index != origin { result[links.formulae[index].id] = links.formulae[origin] }
        return result
    }

    /// Les formules à mettre à jour en même temps que celles choisies : celles qu'elles casseraient,
    /// et leurs dépendances en retard, que brew mettrait à jour de lui-même.
    static func companions(of chosen: Set<String>, among outdated: [BrewPackage]) -> Set<String> {
        let links = Links(outdated)
        var found = Set(links.formulae.indices.filter { chosen.contains(links.formulae[$0].id) })
        var toVisit = Array(found)
        while let index = toVisit.popLast() {
            for other in links.dependencies[index] + links.dependents[index].filter({ links.mayBreak($0, updating: index) })
            where found.insert(other).inserted {
                toVisit.append(other)
            }
        }
        return Set(found.map { links.formulae[$0].id }).subtracting(chosen)
    }

    /// Une formule que la nouvelle version d'une de ses dépendances risque d'empêcher de démarrer.
    struct Breakage: Equatable {
        let formula: BrewPackage
        let dependency: BrewPackage

        /// « compatibilité 6 → 7 »
        var compatibility: String {
            guard let name = formula.runtimeDeps.first(where: dependency.isNamed), let from = formula.depsCompatibility[name],
                  let to = dependency.compatibility else { return tr("compatibilité inconnue") }
            return tr("compatibilité %d → %d", from, to)
        }
    }

    /// Ce que risquent les formules `kept` si elles gardent leur version alors que `updated` changent de version.
    static func breakages(of kept: Set<String>, updating updated: Set<String>, among outdated: [BrewPackage]) -> [Breakage] {
        let links = Links(outdated)
        return links.formulae.indices.filter { kept.contains(links.formulae[$0].id) }.flatMap { index in
            links.dependencies[index]
                .filter { updated.contains(links.formulae[$0].id) && links.mayBreak(index, updating: $0) }
                .map { Breakage(formula: links.formulae[index], dependency: links.formulae[$0]) }
        }
    }

    /// Qui dépend de qui, parmi les formules en retard.
    private struct Links {
        let formulae: [BrewPackage]
        private(set) var dependencies: [[Int]]
        private(set) var dependents: [[Int]]

        init(_ outdated: [BrewPackage]) {
            formulae = outdated.filter { $0.kind == .formula }
            dependencies = Array(repeating: [], count: formulae.count)
            dependents = dependencies
            var index: [String: Int] = [:]
            for (i, f) in formulae.enumerated() {
                index[f.name] = i
                if let fullName = f.fullName { index[fullName] = i }
            }
            for (i, f) in formulae.enumerated() {
                // Celles de la version installée, et celles que la nouvelle version demande.
                for dep in Set((f.runtimeDeps + f.nextDeps).compactMap { index[$0] }) where dep != i {
                    dependencies[i].append(dep)
                    dependents[dep].append(i)
                }
            }
        }

        /// La nouvelle version de `dependency` peut casser la formule installée. Homebrew change le numéro de
        /// compatibilité d'une bibliothèque quand ce qui l'utilise doit être recompilé ; sans numéro, on ne sait pas.
        func mayBreak(_ formula: Int, updating dependency: Int) -> Bool {
            let f = formulae[formula], d = formulae[dependency]
            guard let name = f.runtimeDeps.first(where: d.isNamed) else { return false }
            guard let builtWith = f.depsCompatibility[name], let next = d.compatibility else { return true }
            return builtWith != next
        }
    }
}
