import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Mot de passe administrateur vérifié, gardé en mémoire 15 minutes : une série d'opérations ne le redemande pas.
/// Jamais écrit sur disque, et jamais utilisé par les mises à jour automatiques (elles restent sans mot de passe).
final class AdminPasswordCache: @unchecked Sendable {
    static let shared = AdminPasswordCache()
    static let duration: TimeInterval = 15 * 60

    private let lock = NSLock()
    private var password: String?
    private var expiry = Date.distantPast

    /// Le mot de passe s'il a été vérifié il y a moins de 15 minutes.
    var current: String? {
        lock.lock(); defer { lock.unlock() }
        if Date() >= expiry { password = nil }
        return password
    }

    func store(_ password: String) {
        lock.lock(); defer { lock.unlock() }
        self.password = password
        expiry = Date().addingTimeInterval(Self.duration)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        password = nil
        expiry = .distantPast
    }
}

/// Mot de passe administrateur relu avec l'empreinte (Touch ID), posée dans la fenêtre de Brasseur.
/// Il est chiffré par une clé de la Secure Enclave qui ne sert qu'après l'empreinte (une de celles
/// enregistrées au moment de l'activation) ou le mot de passe du Mac. Brasseur ne garde que cette clé
/// enveloppée (inutilisable hors de ce Mac) et le texte chiffré.
enum TouchIDPassword {
    private struct Stored: Codable {
        /// Clé privée de la Secure Enclave, enveloppée par elle.
        var key: Data
        /// Clé publique éphémère utilisée au chiffrement.
        var ephemeral: Data
        /// Mot de passe chiffré (AES-GCM).
        var box: Data
    }

    /// Touch ID existe sur ce Mac et au moins une empreinte est enregistrée.
    static var isAvailable: Bool {
        SecureEnclave.isAvailable && LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    static var isEnabled: Bool { readItem() != nil }

    /// Chiffre le mot de passe et le range, à la place de l'ancien.
    @discardableResult
    static func save(_ password: String) -> Bool {
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                           [.privateKeyUsage, .biometryCurrentSet, .or, .devicePasscode], nil) else { return false }
        do {
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            let ephemeral = P256.KeyAgreement.PrivateKey()
            let symmetric = derive(try ephemeral.sharedSecretFromKeyAgreement(with: key.publicKey))
            guard let box = try AES.GCM.seal(Data(password.utf8), using: symmetric).combined else { return false }
            let stored = Stored(key: key.dataRepresentation, ephemeral: ephemeral.publicKey.rawRepresentation, box: box)
            return writeItem(try JSONEncoder().encode(stored))
        } catch {
            return false
        }
    }

    /// Déchiffre le mot de passe avec un contexte que l'utilisateur vient de valider par son empreinte.
    /// Efface le mot de passe gardé s'il n'est plus lisible (empreintes changées depuis l'activation, données abîmées).
    static func password(using context: LAContext) -> String? {
        guard let data = readItem(), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        do {
            // Le contexte vient d'être validé : la clé s'en sert sans redemander.
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: stored.key, authenticationContext: context)
            let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: stored.ephemeral)
            let symmetric = derive(try key.sharedSecretFromKeyAgreement(with: ephemeral))
            let plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: stored.box), using: symmetric)
            guard let password = String(data: plain, encoding: .utf8) else { throw CocoaError(.coderInvalidValue) }
            return password
        } catch {
            remove()
            return nil
        }
    }

    static func remove() {
        if let file { try? FileManager.default.removeItem(at: file) }
    }

    private static func derive(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("Brasseur Touch ID".utf8),
                                       sharedInfo: Data(), outputByteCount: 32)
    }

    /// Fichier à part pour chaque identifiant d'app : la copie d'essai ne touche pas à celui de Brasseur.
    /// Pas le trousseau : sans compte développeur Apple, macOS y voit chaque version de Brasseur comme une
    /// nouvelle app et demanderait le mot de passe du trousseau après chaque mise à jour. Le fichier ne
    /// contient rien d'utilisable sans la Secure Enclave de ce Mac et l'empreinte (ou le mot de passe du Mac).
    private static var file: URL? {
        AskpassSession.baseDirectory?.appendingPathComponent("touch-id-\(Bundle.main.bundleIdentifier ?? "Brasseur").json")
    }

    private static func readItem() -> Data? {
        file.flatMap { try? Data(contentsOf: $0) }
    }

    private static func writeItem(_ data: Data) -> Bool {
        guard let file else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return true
        } catch {
            return false
        }
    }
}
