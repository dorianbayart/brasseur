import Foundation

/// Canal entre la commande `brasseur` (Terminal, MCP) et l'app ouverte : une socket Unix dans le dossier
/// temporaire de l'utilisateur, que lui seul peut ouvrir. Une requête par connexion, en JSON sur une ligne ;
/// l'app répond par des lignes JSON : les lignes du journal au fil de l'opération, puis le résultat (`done`).
enum ControlSocket {
    /// Une copie d'essai a son propre identifiant, donc sa propre socket.
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "dev.0xdba.Brasseur" }

    static var path: String {
        (NSTemporaryDirectory() as NSString).appendingPathComponent("\(bundleID).sock")
    }

    /// Adresse de la socket, ou nil si le chemin est trop long pour sockaddr_un.
    static func address(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return addr
    }

    /// Une socket qui n'envoie pas SIGPIPE quand l'autre bout est parti (sinon l'app entière s'arrêterait).
    static func makeSocket() -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }

    /// Écrit tout le tampon ; faux si l'autre bout est parti.
    @discardableResult
    static func write(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw -> Bool in
            guard var p = raw.baseAddress else { return true }
            var left = raw.count
            while left > 0 {
                let n = Darwin.write(fd, p, left)
                if n < 0 { if errno == EINTR { continue }; return false }
                left -= n
                p = p.advanced(by: n)
            }
            return true
        }
    }

    static func encode(_ object: Any) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
            ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }
}

/// Lit une socket ligne à ligne.
final class LineReader {
    private let fd: Int32
    private var buffer = Data()
    /// Une requête ou une ligne de réponse n'a pas à dépasser cette taille.
    private let limit = 16 << 20

    init(fd: Int32) { self.fd = fd }

    /// La ligne suivante, sans le saut de ligne ; nil à la fin du flux ou sur une erreur.
    func next() -> Data? {
        while true {
            if let index = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<index]
                buffer.removeSubrange(buffer.startIndex...index)
                return Data(line)
            }
            guard buffer.count < limit else { return nil }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            guard n > 0 else {
                if buffer.isEmpty { return nil }
                defer { buffer.removeAll() }
                return buffer
            }
            buffer.append(chunk, count: n)
        }
    }
}
