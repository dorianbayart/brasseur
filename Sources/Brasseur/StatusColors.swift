import AppKit
import SwiftUI

/// Une couleur par sens, pour les pastilles, le bandeau, la barre d'état et le journal :
/// - bleu : ce que fait Brasseur (mise à jour en cours, en attente, information) ;
/// - violet : ce qui tourne sur le Mac (app ou programme ouvert, service, extension) ;
/// - orange : un problème à connaître (erreur, échec, hors ligne, paquet obsolète) ;
/// - rouge : un paquet bloqué (désactivé dans Homebrew) ;
/// - vert : réussi ou installé ;
/// - gris : une simple information (admin, épinglé, ignoré, dépendance).
enum StatusTone {
    case activity, running, problem, blocked, success, neutral

    /// Couleur système de base, pour les fonds teintés.
    var base: NSColor {
        switch self {
        case .activity: return .systemBlue
        case .running: return .systemPurple
        case .problem: return .systemOrange
        case .blocked: return .systemRed
        case .success: return .systemGreen
        case .neutral: return .systemGray
        }
    }

    /// Fond teinté d'une pastille ou d'un encadré.
    func fill(_ opacity: Double = 0.15) -> Color { Color(nsColor: base).opacity(opacity) }

    /// Couleur lisible comme texte ou symbole sur le fond des listes, dans les deux thèmes.
    var ink: Color {
        switch self {
        case .activity: return ReadableColor.blue
        case .running: return ReadableColor.purple
        case .problem: return ReadableColor.orange
        case .blocked: return ReadableColor.red
        case .success: return ReadableColor.green
        case .neutral: return Color.secondary
        }
    }
}

/// Couleurs système rendues lisibles sur le fond des listes et du journal.
/// Sur fond blanc, l'orange système (255, 141, 40) n'atteint que 2,2:1 et le vert 2,1:1,
/// loin des 4,5:1 demandés pour du texte. On garde la teinte du système, et on la fonce
/// (thème clair) ou l'éclaircit (thème sombre) juste ce qu'il faut pour atteindre 4,5:1.
enum ReadableColor {
    static let blue = make(.systemBlue)
    static let purple = make(.systemPurple)
    static let orange = make(.systemOrange)
    static let red = make(.systemRed)
    static let green = make(.systemGreen)
    /// L'ambre de la bière de la chope (BeerMug.swift), couleur de la marque.
    static let beer = NSColor(srgbRed: 0.91, green: 0.57, blue: 0.18, alpha: 1)
    static let amber = make(beer)

    /// Contraste minimal visé, celui du texte courant (WCAG AA).
    static let minimumContrast: CGFloat = 4.5

    private static func make(_ base: NSColor) -> Color {
        // Les deux variantes sont calculées une fois : le fournisseur ne fait que choisir.
        let light = adjusted(base, in: .aqua, toward: .black)
        let dark = adjusted(base, in: .darkAqua, toward: .white)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    /// Mélange la couleur vers le noir ou le blanc par pas de 5 % jusqu'au contraste visé
    /// sur les deux fonds des listes de l'apparence donnée : le fond normal (textBackgroundColor)
    /// et celui des lignes alternées des tables, un peu plus foncé en clair et plus clair en sombre.
    static func adjusted(_ base: NSColor, in name: NSAppearance.Name, toward target: NSColor) -> NSColor {
        var color = base
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            guard let fg = base.usingColorSpace(.sRGB),
                  let to = target.usingColorSpace(.sRGB),
                  let bg = NSColor.textBackgroundColor.usingColorSpace(.sRGB) else { return }
            var backgrounds = [bg]
            if let alternate = NSColor.alternatingContentBackgroundColors.last?.usingColorSpace(.sRGB) {
                // Ligne alternée posée sur le fond (elle est translucide en sombre).
                backgrounds.append(mix(bg, alternate, alternate.alphaComponent))
            }
            var candidate = fg
            var fraction: CGFloat = 0
            while backgrounds.contains(where: { contrast(candidate, $0) < minimumContrast }), fraction < 1 {
                fraction += 0.05
                candidate = mix(fg, to, fraction)
            }
            color = candidate
        }
        return color
    }

    /// Mélange dans l'espace sRGB (NSColor.blended passe par un autre espace et fausserait le calcul).
    private static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                alpha: 1)
    }

    /// Rapport de contraste WCAG entre deux couleurs opaques sRGB.
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func luminance(_ c: NSColor) -> CGFloat {
        func channel(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.redComponent) + 0.7152 * channel(c.greenComponent) + 0.0722 * channel(c.blueComponent)
    }
}
