import AppKit
import Foundation

/// Autorisations de macOS dont brew a parfois besoin quand Brasseur le lance.
/// Aucune ne se demande par une fenêtre : Brasseur ne peut qu'ouvrir le bon réglage.
enum Permission {
    /// « Gestion des apps » : modifier une app installée. La remplacer entière n'en a pas besoin.
    case appManagement
    /// « Accès complet au disque » : effacer les données d'une app rangées dans un dossier protégé (--zap).
    case fullDiskAccess

    var openLabel: String {
        switch self {
        case .appManagement: return tr("Ouvrir « Gestion des apps »")
        case .fullDiskAccess: return tr("Ouvrir « Accès complet au disque »")
        }
    }

    private var settingsURL: URL {
        switch self {
        case .appManagement: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")!
        case .fullDiskAccess: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        }
    }

    @MainActor func openSettings() {
        PermissionStore.shared.willOpenSettings(for: self)
        NSWorkspace.shared.open(settingsURL)
    }
}

/// État des deux autorisations, pour les Réglages et la confirmation d'un --zap.
@MainActor
final class PermissionStore: ObservableObject {
    static let shared = PermissionStore()

    /// nil : impossible à vérifier sur cette version de macOS.
    @Published private(set) var fullDiskAccess = PermissionStore.hasFullDiskAccess()
    /// nil : pas encore vérifié, ou aucune app de /Applications ne permet de le vérifier.
    @Published private(set) var appManagement: Bool?

    /// Le test de « Gestion des apps » fait apparaître une demande de macOS quand l'autorisation manque :
    /// une fois refusé, il n'est refait qu'au retour des Réglages Système ouverts par Brasseur.
    private var recheckAppManagement = false
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                          object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PermissionStore.shared.refreshAfterReturn() }
        }
    }

    /// À l'affichage des Réglages.
    func refresh() {
        fullDiskAccess = Self.hasFullDiskAccess()
        if appManagement != false { testAppManagement() }
    }

    fileprivate func willOpenSettings(for permission: Permission) {
        if permission == .appManagement { recheckAppManagement = true }
    }

    private func refreshAfterReturn() {
        fullDiskAccess = Self.hasFullDiskAccess()
        if recheckAppManagement {
            recheckAppManagement = false
            testAppManagement()
        }
    }

    private func testAppManagement() {
        Task {
            let granted = await Task.detached(priority: .utility) { Self.canModifyApps() }.value
            appManagement = granted
        }
    }

    /// Ce fichier ne s'ouvre qu'avec l'accès complet au disque. C'est la base du système et non celle de
    /// l'utilisateur, que Homebrew teste : macOS 27 l'a déplacée, et le test répondait toujours non.
    /// nil quand ce fichier manque aussi : on ne sait pas, ce qui n'est pas un refus.
    nonisolated static func hasFullDiskAccess(path: String = "/Library/Application Support/com.apple.TCC/TCC.db") -> Bool? {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return errno == EPERM || errno == EACCES ? false : nil }
        close(fd)
        return true
    }

    /// Même test que Homebrew : écrire puis effacer un fichier vide dans une app de l'utilisateur.
    /// Seules comptent les apps à son nom et modifiables par lui : les autres demanderaient sudo,
    /// et un refus ne dirait rien de l'autorisation. Brasseur lui-même ne compte pas.
    nonisolated static func canModifyApps() -> Bool? {
        let fm = FileManager.default
        let own = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        guard let names = try? fm.contentsOfDirectory(atPath: "/Applications") else { return nil }
        for name in names.sorted() where name.hasSuffix(".app") {
            let app = "/Applications/" + name
            var info = stat()
            guard lstat(app, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                  info.st_uid == getuid(), info.st_mode & S_IWUSR != 0,
                  URL(fileURLWithPath: app).resolvingSymlinksInPath().path != own else { continue }
            let probe = app + "/.brasseur-write-test"
            let fd = open(probe, O_WRONLY | O_CREAT, 0o644)
            if fd >= 0 {
                close(fd)
                unlink(probe)
                return true
            }
            return errno == EPERM || errno == EACCES ? false : nil
        }
        return nil
    }
}
