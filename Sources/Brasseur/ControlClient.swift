import Foundation

/// Côté commande : envoie une requête à l'app ouverte, en la lançant au besoin, et lit sa réponse.
enum ControlClient {
    struct Unreachable: Error {
        let message: String
    }

    /// Argument passé à l'app lancée par une commande : elle démarre sans ouvrir sa fenêtre.
    static let launchArgument = "--launched-by-command"

    /// - Parameter onLog: lignes du journal de Brasseur, au fil de l'opération.
    /// - Returns: la réponse finale (`done`), avec `ok`, `result`, `text`, `error`, `errors` et `log`.
    static func send(_ command: String, _ args: [String: Any],
                     onLog: (([String: Any]) -> Void)? = nil) throws -> [String: Any] {
        let fd = try connectLaunching()
        defer { close(fd) }
        guard ControlSocket.write(fd, ControlSocket.encode(["command": command, "args": args])) else {
            throw Unreachable(message: tr("Brasseur ne répond pas."))
        }
        let reader = LineReader(fd: fd)
        while let line = reader.next() {
            guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if let log = object["log"] as? [String: Any] {
                onLog?(log)
                continue
            }
            if object["done"] != nil { return object }
        }
        throw Unreachable(message: tr("Brasseur s'est arrêté pendant la commande."))
    }

    private static func connect() -> Int32? {
        guard var address = ControlSocket.address(ControlSocket.path) else { return nil }
        let fd = ControlSocket.makeSocket()
        guard fd >= 0 else { return nil }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result == 0 { return fd }
        close(fd)
        return nil
    }

    private static func connectLaunching() throws -> Int32 {
        if let fd = connect() { return fd }
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app" else {
            throw Unreachable(message: tr("Brasseur n'est pas ouvert."))
        }
        // -g : sans passer devant les autres fenêtres.
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-g", app.path, "--args", launchArgument]
        try? open.run()
        open.waitUntilExit()
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            usleep(200_000)
            if let fd = connect() { return fd }
        }
        throw Unreachable(message: tr("Brasseur ne répond pas. S'il est ouvert, quittez-le puis relancez-le : la commande demande Brasseur %@ ou plus récent.",
                                      AppDelegate.version))
    }
}
