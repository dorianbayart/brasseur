import AppKit
import Foundation

/// Outils de développement d'Apple trop anciens (ou absents) pour cette version de macOS : Homebrew en a besoin
/// pour compiler. Presque tous les paquets arrivent déjà compilés, donc Brasseur continue de fonctionner.
///
/// Le cas courant : après le passage à une nouvelle version de macOS, `brew update` et `brew upgrade` finissent
/// par recompiler pkgconf, échouent faute d'outils à jour, et rendent une erreur alors que tout le reste a réussi.
enum AppleTools: Equatable {
    case commandLineTools, xcode, missing

    /// Ce que dit la sortie de brew, ou nil si elle ne parle pas de ces outils.
    init?(output: String) {
        if output.contains("Your Command Line Tools are below the minimum supported version") { self = .commandLineTools }
        else if output.range(of: #"Xcode .* is below the minimum supported version"#, options: .regularExpression) != nil { self = .xcode }
        else if output.contains("No developer tools installed") { self = .missing }
        else { return nil }
    }

    var actionLabel: String {
        switch self {
        case .commandLineTools: return tr("Mettre à jour les Command Line Tools d'Apple…")
        case .xcode: return tr("Mettre à jour Xcode…")
        case .missing: return tr("Installer les Command Line Tools d'Apple…")
        }
    }

    static var help: String { tr("Homebrew en a besoin pour compiler certains paquets. Tout le reste continue de fonctionner.") }

    /// Ouvre l'endroit où la mise à jour se fait ; Brasseur n'installe rien lui-même.
    @MainActor func openUpdate() {
        switch self {
        case .commandLineTools:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")!)
        case .xcode:
            NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!)
        case .missing:
            // Affiche la fenêtre d'installation de macOS.
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
            process.arguments = ["--install"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }

    /// Change dès que ces outils sont installés ou mis à jour.
    static func installedDates() -> [Date?] {
        ["/Library/Developer/CommandLineTools/usr/bin/clang", "/Applications/Xcode.app/Contents/version.plist"].map {
            (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date
        }
    }
}

extension CommandResult {
    /// brew a rendu une erreur, mais tout ce qu'on lui demandait est fait : il n'a seulement pas pu recompiler
    /// pkgconf pour cette version de macOS, ce qu'il tente de lui-même à la fin d'`update` et d'`upgrade`.
    var onlyPkgconfFailed: Bool {
        guard !ok, !timedOut, !cancelled else { return false }
        let mismatch = "You have pkgconf installed that was built on macOS"
        let output = stdoutString + "\n" + stderr
        guard output.contains("==> Reinstalling pkgconf") || output.contains(mismatch) else { return false }
        let errors = output.split(separator: "\n").map(String.init).filter { $0.hasPrefix("Error") || $0.hasPrefix("fatal") }
        return !errors.isEmpty && errors.allSatisfy { $0.contains(mismatch) || AppleTools(output: $0) != nil }
    }
}

/// `Brasseur --selftest --tools-test` : sorties de brew relevées sur macOS 27.3.1 avec les Command Line Tools 26.4.1.
enum AppleToolsTest {
    static func run() -> Bool {
        var ok = true
        func check(_ name: String, _ condition: Bool) {
            print("\(condition ? "ok" : "ÉCHEC") \(name)")
            if !condition { ok = false }
        }
        func result(_ stdout: String, _ stderr: String, status: Int32 = 1, cancelled: Bool = false) -> CommandResult {
            CommandResult(status: status, stdout: Data(stdout.utf8), stderr: stderr, timedOut: false, cancelled: cancelled)
        }
        let tools = """
        Error: Your Command Line Tools are below the minimum supported version.

        Update them from Software Update in System Settings.
        You should download the Command Line Tools for Xcode 27.0.
        """
        let update = "==> Updating Homebrew...\nAlready up-to-date.\n==> Reinstalling pkgconf \n"
        check("brew update : seul pkgconf a échoué", result(update, tools).onlyPkgconfFailed)
        check("les Command Line Tools sont reconnus", AppleTools(output: tools) == .commandLineTools)
        check("Xcode est reconnu", AppleTools(output: "Error: Xcode 26.4 at /Applications/Xcode.app is below the minimum supported version.") == .xcode)
        check("les outils absents sont reconnus", AppleTools(output: "Error: No developer tools installed.") == .missing)
        check("compilation de pkgconf ratée",
              result(update, "Error: You have pkgconf installed that was built on macOS 26.7,\n        but you are running macOS 27.").onlyPkgconfFailed)
        check("une autre erreur reste un échec", !result(update, "Error: wget: SHA-256 mismatch\n" + tools).onlyPkgconfFailed)
        check("une erreur de git reste un échec", !result(update, "fatal: unable to access 'https://github.com/'\n" + tools).onlyPkgconfFailed)
        check("un paquet impossible à compiler reste un échec", !result("==> Upgrading exemple\n", tools).onlyPkgconfFailed)
        check("sans réseau, reste un échec", !result("==> Updating Homebrew...\n", "fatal: Could not resolve host: github.com").onlyPkgconfFailed)
        check("arrêté à la demande", !result(update, tools, cancelled: true).onlyPkgconfFailed)
        check("une réussite n'est pas concernée", !result(update, "", status: 0).onlyPkgconfFailed)
        return ok
    }
}
