import Foundation

/// `Brasseur --selftest --deps-test` : vérifie la liste « Utilisé par » sur un faux `brew info --json=v2`,
/// casks compris, sans brew. Quitte avec le code 1 si une vérification échoue.
enum DependentsTest {
    private static let info = """
    {"formulae": [
      {"name": "xz", "installed": [{"version": "5.8", "installed_on_request": true, "runtime_dependencies": []}]},
      {"name": "zstd", "installed": [{"version": "1.5", "installed_on_request": false,
        "runtime_dependencies": [{"full_name": "xz"}]}]},
      {"name": "curl", "installed": [{"version": "8.0", "installed_on_request": true,
        "runtime_dependencies": [{"full_name": "zstd"}, {"full_name": "xz"}]}]},
      {"name": "docker", "installed": [{"version": "29", "installed_on_request": true, "runtime_dependencies": []}]}
    ], "casks": [
      {"token": "outil", "installed": "1.0", "depends_on": {"formula": ["zstd"], "macos": {">=": ["13"]}}},
      {"token": "docker", "installed": "4.0", "depends_on": {}},
      {"token": "lanceur", "installed": "2.0", "depends_on": {"cask": ["outil", "docker"]}},
      {"token": "sans-dependance", "installed": "1.0", "depends_on": []}
    ]}
    """

    static func run() -> Bool {
        guard let packages = try? BrewParser.packages(info: Data(info.utf8), outdated: nil, services: nil) else {
            print("ÉCHEC  lecture du JSON"); return false
        }
        func names(_ kind: PackageKind, _ name: String) -> [String] {
            guard let p = packages.first(where: { $0.kind == kind && $0.name == name }) else { return ["absent"] }
            return BrewPackage.dependents(of: p, among: packages).map(\.id)
        }
        let checks: [(String, [String], [String])] = [
            // Les formules d'abord installées à la main (curl), puis les dépendances (zstd) ; les casks, directement ou non.
            ("xz", names(.formula, "xz"), ["formula:curl", "cask:lanceur", "cask:outil", "formula:zstd"]),
            ("zstd", names(.formula, "zstd"), ["formula:curl", "cask:lanceur", "cask:outil"]),
            ("outil", names(.cask, "outil"), ["cask:lanceur"]),
            // Un cask et une formule du même nom ne se confondent pas.
            ("cask docker", names(.cask, "docker"), ["cask:lanceur"]),
            ("formule docker", names(.formula, "docker"), []),
            ("curl", names(.formula, "curl"), []),
        ]
        var failures = 0
        for (name, got, expected) in checks {
            let ok = got == expected
            if !ok { failures += 1 }
            print("\(ok ? "ok    " : "ÉCHEC ") \(name)\(ok ? "" : " : \(got) au lieu de \(expected)")")
        }
        print(failures == 0 ? "Utilisé par : tout est bon." : "Utilisé par : \(failures) échec(s).")
        return failures == 0
    }
}
