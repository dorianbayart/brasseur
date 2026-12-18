import AppKit
import Combine

/// Couleur de la pastille du nombre de mises à jour, sur la chope et sur l'icône du Dock.
enum BadgeColor: String, CaseIterable, Identifiable {
    case red, amber, monochrome

    var id: String { rawValue }

    var label: String {
        switch self {
        case .red: return tr("Rouge")
        case .amber: return tr("Ambrée")
        case .monochrome: return tr("Monochrome")
        }
    }

    /// Fond de la pastille, dans l'apparence courante (à appeler dans performAsCurrentDrawingAppearance).
    var fill: NSColor {
        switch self {
        case .red: return .systemRed
        case .amber: return NSColor(srgbRed: 0.71, green: 0.34, blue: 0.06, alpha: 1)
        case .monochrome: return NSColor.labelColor.withAlphaComponent(1)
        }
    }

    /// Chiffres : blancs sur le rouge et l'ambre ; en monochrome, de la couleur opposée au texte.
    func ink(dark: Bool) -> NSColor {
        self == .monochrome ? (dark ? .black : .white) : .white
    }

    /// « 12 », ou « 99+ » au-delà : la pastille reste petite.
    static func text(_ count: Int) -> String { count > 99 ? "99+" : "\(count)" }
}

/// Icône du Dock : l'icône de l'app avec, dans son coin, la pastille du nombre de mises à jour
/// (mêmes réglages que la chope de la barre des menus), ou le point orange d'un échec, qui passe avant.
@MainActor
final class DockTileController {
    enum Mark: Equatable {
        case none, failure
        case count(Int, BadgeColor)
    }

    private let view = DockTileView()
    private var observation: AnyCancellable?
    private var appearance: NSKeyValueObservation?
    private var scheduled = false
    private var model: AppModel { AppModel.shared }

    init() {
        observation = model.objectWillChange.sink { [weak self] _ in
            guard let self, !self.scheduled else { return }
            self.scheduled = true
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.scheduled = false
                    self.refresh()
                }
            }
        }
        // Le monochrome suit le thème clair ou sombre.
        appearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh(force: true) } }
        }
        refresh()
    }

    /// Le Dock n'a pas de chope qui se remplit : le nombre y reste pendant les mises à jour.
    private var mark: Mark {
        if CardState(model).mug.mark == .failure { return .failure }
        let count = model.pendingCount
        return count > 0 ? .count(count, model.badgeColor) : .none
    }

    private func refresh(force: Bool = false) {
        let mark = mark
        guard force || mark != view.mark else { return }
        view.mark = mark
        let tile = NSApp.dockTile
        tile.badgeLabel = nil
        if mark == .none {
            tile.contentView = nil
        } else {
            view.frame = NSRect(origin: .zero, size: tile.size)
            tile.contentView = view
        }
        tile.display()
    }
}

/// L'icône de l'app et sa pastille, dessinées pour le Dock.
private final class DockTileView: NSView {
    var mark = DockTileController.Mark.none

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage?.draw(in: bounds)
        let side = min(bounds.width, bounds.height)
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            switch mark {
            case .none:
                return
            case .failure:
                let d = side * 0.26
                badge(NSRect(x: bounds.maxX - d - side * 0.03, y: bounds.maxY - d - side * 0.03, width: d, height: d),
                      fill: .systemOrange, side: side)
            case .count(let count, let color):
                // Proportions de la pastille rouge que macOS dessine sur les icônes du Dock.
                let height = side * 0.34
                let text = NSAttributedString(string: BadgeColor.text(count), attributes: [
                    .font: NSFont.systemFont(ofSize: side * 0.23, weight: .semibold),
                    .foregroundColor: color.ink(dark: dark),
                ])
                let size = text.size()
                let width = max(height, size.width + height * 0.6)
                let rect = NSRect(x: bounds.maxX - width - side * 0.02, y: bounds.maxY - height - side * 0.02,
                                  width: width, height: height)
                badge(rect, fill: color.fill, side: side)
                text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            }
        }
    }

    private func badge(_ rect: NSRect, fill: NSColor, side: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = side * 0.03
        shadow.shadowOffset = NSSize(width: 0, height: -side * 0.01)
        shadow.set()
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
