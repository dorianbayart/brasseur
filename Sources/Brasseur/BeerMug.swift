import AppKit
import SwiftUI

/// Ce que montre la chope : son niveau, ses bulles et un éventuel problème.
struct MugState: Equatable {
    enum Mark { case none, offline, failure }
    /// De 0 (vide) à 1 (pleine, avec sa mousse).
    var level: Double = 0
    /// Bulles et vagues : seulement pendant que Brasseur travaille.
    var lively = false
    var mark = Mark.none
}

/// Pastille du nombre de mises à jour, posée sur le coin de la chope de la barre des menus.
struct MugBadge: Equatable {
    var text: String
    var color: BadgeColor
}

/// Outils communs à la chope et à la vague de la carte.
/// Les animations sont confiées à Core Animation : redessiner l'icône 10 fois par seconde dans la barre
/// des menus occupait 12 % d'un cœur, alors que des calques animés par macOS ne coûtent presque rien à l'app.
@MainActor
private enum Beer {
    static let amber = NSColor(srgbRed: 0.91, green: 0.57, blue: 0.18, alpha: 1)
    static let cream = NSColor(srgbRed: 1, green: 0.97, blue: 0.91, alpha: 1)
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Surface ondulée, répétée pour glisser d'une période sans raccord visible.
    static func wave(width: CGFloat, height: CGFloat, period: CGFloat, amplitude: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -period, y: height))
        var x = -period
        while x <= width + period {
            path.addLine(to: CGPoint(x: x, y: amplitude * sin(2 * .pi * x / period)))
            x += period / 24
        }
        path.addLine(to: CGPoint(x: x, y: height))
        path.closeSubpath()
        return path
    }

    static func drift(_ period: CGFloat, duration: Double) -> CAAnimation {
        let move = CABasicAnimation(keyPath: "transform.translation.x")
        move.fromValue = 0
        move.toValue = -period
        move.duration = duration
        return forever(move)
    }

    /// Une bulle monte de `height` points et disparaît à la surface.
    static func rise(_ height: CGFloat, duration: Double, delay: Double) -> CAAnimation {
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        move.fromValue = 0
        move.toValue = -height
        move.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        fade.keyTimes = [0, 0.2, 0.85, 1]
        let group = CAAnimationGroup()
        group.animations = [move, fade]
        group.duration = duration
        group.timeOffset = delay
        return forever(group)
    }

    private static func forever(_ animation: CAAnimation) -> CAAnimation {
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    static func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// Changement de niveau : rapide au départ, doux à l'arrivée ; immédiat si « Réduire les animations » est activé.
    static func pouring(animated: Bool, _ change: () -> Void) {
        guard animated, !reduceMotion else { return withoutAnimation(change) }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.9)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1))
        change()
        CATransaction.commit()
    }
}

/// La chope de Brasseur : dans la barre des menus (compacte) et dans la carte du menu.
/// Dessinée dans un carré de 24 unités, l'origine en haut à gauche.
final class BeerMugView: NSView {
    var state = MugState() { didSet { if state != oldValue { update(from: oldValue) } } }
    /// Ambrée, ou de la couleur du texte (réglage « Monochrome »).
    var amber = true { didSet { if amber != oldValue { recolor() } } }
    /// Barre des menus seulement. La chope est découpée autour : la barre est transparente sur le fond d'écran.
    var badge: MugBadge? { didSet { if badge != oldValue { placeBadge() } } }
    /// Ce que la pastille dépasse à droite de la chope, en points : la place à réserver dans la barre.
    private(set) var badgeOverflow: CGFloat = 0

    private let compact: Bool
    private let unit: CGFloat
    private let art = CALayer(), body = CALayer(), glass = CALayer()
    private let liquid = CAShapeLayer(), surface = CAShapeLayer(), liquidHolder = CALayer()
    private let outline = CAShapeLayer(), foam = CAShapeLayer(), dot = CAShapeLayer(), slash = CAShapeLayer()
    private var bubbles: [CALayer] = []
    private let badgeHolder = CALayer(), badgeShape = CAShapeLayer(), badgeText = CATextLayer()
    /// Place de la pastille et de son liseré vide, dans les coordonnées de la chope (origine en haut à gauche).
    private var badgeHole: CGRect?
    private static let period: CGFloat = 12
    /// Intérieur du verre.
    private static let inside = CGRect(x: 4.45, y: 8.15, width: 11.1, height: 12.6)

    init(side: CGFloat, compact: Bool) {
        self.compact = compact
        unit = side / 24
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        build()
        update(from: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override var intrinsicContentSize: NSSize { NSSize(width: 24 * unit, height: 24 * unit) }
    /// Les clics vont au bouton de la barre des menus, ou au menu.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); recolor() }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        Beer.withoutAnimation {
            for layer in [liquid, surface, outline, foam, dot, slash, badgeShape, badgeText] as [CALayer] + bubbles { layer.contentsScale = scale }
        }
    }

    private func scaled(_ path: CGPath) -> CGPath {
        var t = CGAffineTransform(scaleX: unit, y: unit)
        return path.copy(using: &t) ?? path
    }

    private func build() {
        art.isGeometryFlipped = true
        art.frame = bounds
        layer?.addSublayer(art)
        art.addSublayer(body)
        body.frame = bounds

        let inside = Self.inside
        glass.frame = CGRect(x: inside.minX * unit, y: inside.minY * unit, width: inside.width * unit, height: inside.height * unit)
        glass.cornerRadius = 1.4 * unit
        glass.masksToBounds = true
        body.addSublayer(glass)
        glass.addSublayer(liquidHolder)
        liquidHolder.frame = glass.bounds
        let wave = Beer.wave(width: inside.width, height: inside.height + 4, period: Self.period, amplitude: 0.55)
        liquid.path = scaled(wave)
        surface.path = scaled(wave)
        surface.fillColor = nil
        surface.lineWidth = 1.1 * unit
        liquidHolder.addSublayer(liquid)
        liquidHolder.addSublayer(surface)

        // Deux bulles assez grosses dans la barre des menus : davantage serait illisible à cette taille.
        let spots: [(x: CGFloat, r: CGFloat)] = compact ? [(3.4, 1.35), (7.7, 1.2)]
            : [(2.2, 0.75), (4.8, 1.05), (7.2, 0.6), (9.2, 0.9), (3.5, 0.55)]
        for spot in spots {
            let bubble = CALayer()
            bubble.frame = CGRect(x: (spot.x - spot.r) * unit, y: (inside.height - 0.8 - spot.r) * unit,
                                  width: 2 * spot.r * unit, height: 2 * spot.r * unit)
            bubble.cornerRadius = spot.r * unit
            bubble.opacity = 0
            glass.addSublayer(bubble)
            bubbles.append(bubble)
        }

        // La mousse. Dans la barre des menus, un vide la sépare du bord du verre : sans lui,
        // mousse et verre ne formaient qu'une tache à cette taille.
        let base: CGFloat = compact ? 5.0 : 7.2
        var head: CGPath = CGPath(roundedRect: CGRect(x: 3.0, y: 2.9, width: 14, height: base - 2.9), cornerWidth: 1.05, cornerHeight: 1.05, transform: nil)
        for (x, y, r) in [(5.0, 3.3, 2.2), (9.7, 2.8, 2.5), (14.6, 3.3, 2.2)] as [(CGFloat, CGFloat, CGFloat)] {
            head = head.union(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil))
        }
        foam.path = scaled(head)
        foam.lineWidth = (compact ? 0.9 : 1.2) * unit
        foam.lineJoin = .round
        body.addSublayer(foam)

        let shape = CGMutablePath()
        shape.addRoundedRect(in: CGRect(x: 3.6, y: 7.3, width: 12.8, height: 14.3), cornerWidth: 2.3, cornerHeight: 2.3)
        shape.move(to: CGPoint(x: 16.6, y: 10))
        shape.addLine(to: CGPoint(x: 18.4, y: 10))
        shape.addArc(tangent1End: CGPoint(x: 20.8, y: 10), tangent2End: CGPoint(x: 20.8, y: 14), radius: 2.4)
        shape.addArc(tangent1End: CGPoint(x: 20.8, y: 18.2), tangent2End: CGPoint(x: 16.6, y: 18.2), radius: 2.4)
        shape.addLine(to: CGPoint(x: 16.6, y: 18.2))
        outline.path = scaled(shape)
        outline.fillColor = nil
        outline.lineWidth = 1.7 * unit
        body.addSublayer(outline)

        dot.path = scaled(CGPath(ellipseIn: CGRect(x: 17.4, y: 1.2, width: 6, height: 6), transform: nil))
        art.addSublayer(dot)
        let line = CGMutablePath()
        line.move(to: CGPoint(x: 2.2, y: 3.6))
        line.addLine(to: CGPoint(x: 21.4, y: 22.4))
        slash.path = scaled(line)
        slash.lineWidth = 1.7 * unit
        slash.lineCap = .round
        art.addSublayer(slash)

        badgeHolder.isHidden = true
        badgeHolder.addSublayer(badgeShape)
        badgeText.alignmentMode = .center
        badgeHolder.addSublayer(badgeText)
        layer?.addSublayer(badgeHolder)
        recolor()
    }

    /// Comme la pastille du Dock, en plus petit : en haut à droite, sur le coin de la mousse et de l'anse.
    private func placeBadge() {
        Beer.withoutAnimation {
            defer { updateMask(); recolor() }
            guard compact, let badge else {
                badgeHolder.isHidden = true
                badgeHole = nil
                badgeOverflow = 0
                return
            }
            let k = bounds.height / 18, side = bounds.height
            let font = NSFont.monospacedDigitSystemFont(ofSize: 8.5 * k, weight: .bold)
            let textWidth = ceil(NSAttributedString(string: badge.text, attributes: [.font: font]).size().width)
            let height = 11 * k, width = max(height, textWidth + 5 * k), x = 12.5 * k, top = -1.5 * k, gap = 1.3 * k
            // La vue n'est pas retournée : y part du bas.
            badgeHolder.frame = CGRect(x: x, y: side - top - height, width: width, height: height)
            badgeShape.path = CGPath(roundedRect: badgeHolder.bounds, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil)
            badgeText.string = badge.text
            badgeText.font = font
            badgeText.fontSize = font.pointSize
            // CATextLayer pose la première ligne en haut : la ligne de base vient sous l'ascendante.
            // Le milieu des chiffres (la moitié de la hauteur des capitales) tombe au milieu de la pastille.
            let baseline = height / 2 - font.capHeight / 2
            badgeText.frame = CGRect(x: 0, y: baseline + font.descender, width: width, height: font.ascender - font.descender)
            badgeHolder.isHidden = false
            badgeHole = CGRect(x: x - gap, y: top - gap, width: width + 2 * gap, height: height + 2 * gap)
            badgeOverflow = max(0, x + width + 0.5 * k - side)
        }
    }

    private func recolor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ink = NSColor.labelColor.withAlphaComponent(1).cgColor
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            Beer.withoutAnimation {
                liquid.fillColor = amber ? Beer.amber.cgColor : ink
                surface.strokeColor = amber ? Beer.cream.cgColor : nil
                foam.fillColor = amber ? Beer.cream.cgColor : ink
                foam.strokeColor = ink
                outline.strokeColor = ink
                slash.strokeColor = ink
                dot.fillColor = NSColor.systemOrange.cgColor
                let bubble = amber ? Beer.cream : (dark ? NSColor.black : .white)
                for layer in bubbles { layer.backgroundColor = bubble.cgColor }
                if let badge {
                    badgeShape.fillColor = badge.color.fill.cgColor
                    badgeText.foregroundColor = badge.color.ink(dark: dark).cgColor
                }
            }
        }
    }

    private func update(from old: MugState?) {
        let height = Self.inside.height * unit
        let level = min(max(state.level, 0), 1)
        Beer.withoutAnimation {
            dot.isHidden = state.mark != .failure
            slash.isHidden = state.mark != .offline
            foam.isHidden = level < 1
        }
        updateMask()
        // Vide : la surface passe entièrement sous le verre. Pleine : elle touche le bord.
        let y = level >= 1 ? -1.5 * unit : (1 - level) * (height + 1.5 * unit)
        Beer.pouring(animated: old != nil) { liquidHolder.position.y = height / 2 + y }

        guard old?.lively != state.lively || old?.level != state.level else { return }
        let moving = state.lively && !Beer.reduceMotion
        for layer in [liquid, surface] {
            if moving, layer.animation(forKey: "drift") == nil {
                layer.add(Beer.drift(Self.period * unit, duration: 2.4), forKey: "drift")
            } else if !moving {
                layer.removeAnimation(forKey: "drift")
            }
        }
        for (i, bubble) in bubbles.enumerated() {
            bubble.removeAnimation(forKey: "rise")
            guard moving else { continue }
            let way = max(2, CGFloat(level) * Self.inside.height - 1.6) * unit
            bubble.add(Beer.rise(way, duration: 1.7, delay: Double(i) * (compact ? 0.85 : 0.37)), forKey: "rise")
        }
    }

    /// Découpes de la chope : autour de la barre oblique (hors ligne), pour qu'elle reste lisible,
    /// et autour de la pastille, pour qu'elle s'en détache.
    private func updateMask() {
        var cuts: [CGPath] = []
        if state.mark == .offline {
            let band = CGMutablePath()
            band.move(to: CGPoint(x: 2.2, y: 3.6))
            band.addLine(to: CGPoint(x: 21.4, y: 22.4))
            cuts.append(scaled(band.copy(strokingWithWidth: 4.6, lineCap: .round, lineJoin: .round, miterLimit: 1)))
        }
        if let hole = badgeHole {
            cuts.append(CGPath(roundedRect: hole, cornerWidth: hole.height / 2, cornerHeight: hole.height / 2, transform: nil))
        }
        Beer.withoutAnimation {
            guard !cuts.isEmpty else { body.mask = nil; return }
            var path: CGPath = scaled(CGPath(rect: CGRect(x: -2, y: -2, width: 28, height: 28), transform: nil))
            for cut in cuts { path = path.subtracting(cut) }
            let mask = CAShapeLayer()
            mask.path = path
            body.mask = mask
        }
    }
}

/// La bière qui monte derrière le texte de la carte, dans la couleur de l'état.
final class BeerWaveView: NSView {
    struct State: Equatable {
        var level: Double = 0
        var lively = false
        /// Visible seulement pendant le travail ; la carte redevient calme ensuite.
        var visible = false
    }
    var state = State() { didSet { if state != oldValue { refresh(animated: true) } } }

    private let art = CALayer(), holder = CALayer(), wave = CAShapeLayer()
    private var bubbles: [CALayer] = []
    private static let period: CGFloat = 150
    private static let spots: [(x: CGFloat, r: CGFloat)] = [(0.30, 2.5), (0.47, 4), (0.63, 2), (0.79, 3.5), (0.92, 2.5)]
    private var drawnSize = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(art)
        art.isGeometryFlipped = true
        art.masksToBounds = true
        art.addSublayer(holder)
        holder.addSublayer(wave)
        for _ in Self.spots {
            let bubble = CALayer()
            bubble.opacity = 0
            art.addSublayer(bubble)
            bubbles.append(bubble)
        }
        recolor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); recolor() }

    override func layout() {
        super.layout()
        guard bounds.size != drawnSize, bounds.width > 0 else { return }
        drawnSize = bounds.size
        Beer.withoutAnimation {
            art.frame = bounds
            holder.frame = bounds
            wave.path = Beer.wave(width: bounds.width, height: bounds.height + 20, period: Self.period, amplitude: 4)
            for (bubble, spot) in zip(bubbles, Self.spots) {
                bubble.frame = CGRect(x: spot.x * bounds.width, y: bounds.height - spot.r, width: 2 * spot.r, height: 2 * spot.r)
                bubble.cornerRadius = spot.r
            }
        }
        refresh(animated: false)
    }

    private func recolor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            Beer.withoutAnimation {
                wave.fillColor = NSColor.systemBlue.withAlphaComponent(0.18).cgColor
                for bubble in bubbles { bubble.backgroundColor = NSColor.white.withAlphaComponent(dark ? 0.16 : 0.6).cgColor }
            }
        }
    }

    private func refresh(animated: Bool) {
        guard drawnSize.height > 0 else { return }
        let level = min(max(state.level, 0), 1), height = drawnSize.height
        Beer.pouring(animated: animated) {
            holder.position.y = height / 2 + (level >= 1 ? -6 : (1 - level) * (height + 6))
            art.opacity = state.visible ? 1 : 0
        }
        let moving = state.lively && state.visible && !Beer.reduceMotion
        if moving, wave.animation(forKey: "drift") == nil {
            wave.add(Beer.drift(Self.period, duration: 5), forKey: "drift")
        } else if !moving {
            wave.removeAnimation(forKey: "drift")
        }
        for (i, bubble) in bubbles.enumerated() {
            bubble.removeAnimation(forKey: "rise")
            guard moving else { continue }
            bubble.add(Beer.rise(max(14, level * height), duration: 3.4, delay: Double(i) * 0.75), forKey: "rise")
        }
    }
}

struct BeerMug: NSViewRepresentable {
    let state: MugState
    let side: CGFloat

    func makeNSView(context: Context) -> BeerMugView {
        let view = BeerMugView(side: side, compact: false)
        view.state = state
        return view
    }

    func updateNSView(_ view: BeerMugView, context: Context) { view.state = state }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BeerMugView, context: Context) -> CGSize? {
        CGSize(width: side, height: side)
    }
}

struct BeerWave: NSViewRepresentable {
    let state: BeerWaveView.State

    func makeNSView(context: Context) -> BeerWaveView {
        let view = BeerWaveView()
        view.state = state
        return view
    }

    func updateNSView(_ view: BeerWaveView, context: Context) { view.state = state }
}
