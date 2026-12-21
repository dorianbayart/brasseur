import Foundation

/// Point d'entrée : `brasseur <commande>` (Terminal, MCP) ou l'app.
@main
enum Entry {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if let first = arguments.first, CLI.isCommand(first) {
            reexecFromBundle()
            CLI.main(arguments)
        }
        BrasseurApp.main()
    }

    /// Lancé par un lien (celui que Homebrew pose dans son dossier bin), le programme ne trouve pas son app :
    /// ni son identifiant (donc la socket), ni sa langue. Il repart alors depuis son vrai chemin.
    private static func reexecFromBundle() {
        guard Bundle.main.bundleURL.pathExtension != "app" else { return }
        var size = UInt32(0)
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size) + 1)
        guard _NSGetExecutablePath(&buffer, &size) == 0, let real = realpath(buffer, nil) else { return }
        let path = String(cString: real)
        free(real)
        // …/Brasseur.app/Contents/MacOS/Brasseur
        guard path.hasSuffix(".app/Contents/MacOS/Brasseur") || path.contains(".app/Contents/MacOS/") else { return }
        guard path != String(cString: buffer) else { return }
        var argv: [UnsafeMutablePointer<CChar>?] = CommandLine.arguments.map { strdup($0) }
        argv[0] = strdup(path)
        argv.append(nil)
        execv(path, argv)
    }
}
