// Pilote la copie de tournage de Brasseur : ordres, touches, fenêtres et vidéo. Voir scripts/tournage.sh.
//   pilote vers <pid> <titre> [durée] [h] [clic]
//                                             glisse le pointeur jusqu'à l'élément de l'app qui porte ce titre
//                                             (ligne de menu, bouton, texte), trouvé par l'accessibilité ;
//                                             « h » : d'abord à l'horizontale (pour entrer dans un sous-menu sans
//                                             passer sur les lignes voisines) ; « clic » : clique à l'arrivée
//   pilote touches <pid> <code[@pause]>…      touches envoyées à l'app seule (un menu ouvert reste ouvert)
//   pilote tape <pid> <texte>                 texte tapé lettre par lettre
//   pilote ligne <pid> <rang> [durée] [h]    glisse le pointeur sur une ligne du dernier menu ouvert (24 points
//                                             par ligne) : pour les lignes dessinées par Brasseur, dont
//                                             l'accessibilité ne donne pas la position
//   pilote ou <pid> <titre>                   cadre de cet élément (points, origine en haut à gauche)
//   pilote fenetres <pid>                     id, niveau et cadre (points, origine en haut à gauche)
//   pilote filme <pid> <sortie.mov> <secondes> [x,y,l,h de l'icône de la barre]
//       filme l'écran principal avec les seules fenêtres de l'app (et son icône de la barre des menus),
//       puis écrit « CADRE x y l h » : le rectangle qu'elles ont occupé.
import AVFoundation
import AppKit
import CoreGraphics
import ScreenCaptureKit

@main
struct Pilote {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else { fail("commande manquante") }
        switch command {
        case "vers":
            guard args.count >= 3, let pid = pid_t(args[1]) else { fail("pilote vers <pid> <titre> [durée] [h] [clic]") }
            guard let frame = element(in: AXUIElementCreateApplication(pid), titled: args[2], depth: 0) else {
                fail("élément introuvable : \(args[2])")
            }
            let options = args.dropFirst(3)
            let duration = options.compactMap(Double.init).first ?? 0.6
            // Sur le texte, un peu à gauche du centre, comme le ferait une main.
            let target = CGPoint(x: frame.minX + min(frame.width * 0.4, 70), y: frame.midY)
            move(to: target, duration: duration, horizontalFirst: options.contains("h"))
            if options.contains("clic") { click(at: target) }
        case "touches":
            guard args.count >= 3, let pid = pid_t(args[1]) else { fail("pilote touches <pid> <code[@pause]>…") }
            for spec in args.dropFirst(2) {
                let parts = spec.split(separator: "@")
                guard let code = CGKeyCode(parts[0]) else { fail("touche illisible : \(spec)") }
                key(pid, code)
                usleep(useconds_t((parts.count > 1 ? Double(parts[1]) ?? 0.35 : 0.35) * 1_000_000))
            }
        case "tape":
            guard args.count == 3, let pid = pid_t(args[1]) else { fail("pilote tape <pid> <texte>") }
            for character in args[2] {
                key(pid, 0, text: String(character))
                usleep(useconds_t(Double.random(in: 0.08...0.16) * 1_000_000))
            }
        case "souris", "clic":
            // Le pointeur glisse jusqu'au point (en points, origine en haut à gauche), puis clique pour « clic ».
            guard args.count >= 3, let x = Double(args[1]), let y = Double(args[2]) else { fail("pilote souris|clic <x> <y> [durée]") }
            glide(to: CGPoint(x: x, y: y), duration: args.count > 3 ? Double(args[3]) ?? 0.6 : 0.6)
            if command == "clic" { click(at: CGPoint(x: x, y: y)) }
        case "ligne":
            guard args.count >= 3, let pid = pid_t(args[1]), let rank = Int(args[2]),
                  let menu = windows(of: pid).filter({ $0.layer == 101 }).max(by: { $0.id < $1.id }) else {
                fail("pilote ligne <pid> <rang> [durée] [h]")
            }
            let options = args.dropFirst(3)
            let target = CGPoint(x: menu.frame.minX + 60, y: menu.frame.minY + 17 + CGFloat(rank - 1) * 24)
            move(to: target, duration: options.compactMap(Double.init).first ?? 0.6, horizontalFirst: options.contains("h"))
        case "ou":
            guard args.count == 3, let pid = pid_t(args[1]),
                  let frame = element(in: AXUIElementCreateApplication(pid), titled: args[2], depth: 0) else { fail("pilote ou <pid> <titre>") }
            print(Int(frame.minX), Int(frame.minY), Int(frame.width), Int(frame.height))
        case "fenetres":
            guard args.count == 2, let pid = pid_t(args[1]) else { fail("pilote fenetres <pid>") }
            for w in windows(of: pid) { print(w.id, w.layer, Int(w.frame.minX), Int(w.frame.minY), Int(w.frame.width), Int(w.frame.height), w.name) }
        case "filme":
            guard args.count >= 4, let pid = pid_t(args[1]), let seconds = Double(args[3]) else {
                fail("pilote filme <pid> <sortie.mov> <secondes> [x,y,l,h]")
            }
            let bar = args.count > 4 ? rect(args[4]) : nil
            do { try await film(pid: pid, to: URL(fileURLWithPath: args[2]), seconds: seconds, bar: bar) }
            catch { fail("tournage impossible : \(error)") }
        default:
            fail("commande inconnue : \(command)")
        }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }

    static func key(_ pid: pid_t, _ code: CGKeyCode, text: String? = nil) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            if let text {
                let units = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event.postToPid(pid)
            usleep(30_000)
        }
    }

    static func move(to target: CGPoint, duration: Double, horizontalFirst: Bool) {
        if horizontalFirst {
            let start = CGEvent(source: nil)?.location ?? target
            glide(to: CGPoint(x: target.x, y: start.y), duration: duration * 0.45)
            glide(to: target, duration: duration * 0.55)
        } else {
            glide(to: target, duration: duration)
        }
    }

    static func click(at point: CGPoint) {
        usleep(150_000)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.setIntegerValueField(.mouseEventClickState, value: 1)
            event?.post(tap: .cghidEventTap)
            usleep(110_000)
        }
    }

    /// Glissement du pointeur, accéléré puis freiné, à 120 positions par seconde.
    static func glide(to target: CGPoint, duration: Double) {
        let start = CGEvent(source: nil)?.location ?? target
        let steps = max(1, Int(duration * 120))
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
            let p = CGPoint(x: start.x + (target.x - start.x) * e, y: start.y + (target.y - start.y) * e)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(useconds_t(duration / Double(steps) * 1_000_000))
        }
    }

    /// Premier élément visible dont le titre (ou la description) commence par ce texte, en largeur d'abord.
    static func element(in root: AXUIElement, titled title: String, depth: Int) -> CGRect? {
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        while !queue.isEmpty {
            let (e, d) = queue.removeFirst()
            for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success, let text = value as? String,
                   text.hasPrefix(title), let frame = frame(of: e), frame.width > 0 { return frame }
            }
            guard d < 12 else { continue }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &children) == .success,
               let list = children as? [AXUIElement] {
                queue.append(contentsOf: list.map { ($0, d + 1) })
            }
        }
        return nil
    }

    static func frame(of e: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &size) == .success else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &p)
        AXValueGetValue(size as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    static func rect(_ text: String) -> CGRect? {
        let n = text.split(separator: ",").compactMap { Double($0) }
        return n.count == 4 ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : nil
    }

    struct Window { let id: Int; let layer: Int; let frame: CGRect; let name: String }

    /// Fenêtres visibles de l'app, sans le décor ni les fenêtres minuscules de SwiftUI.
    static func windows(of pid: pid_t) -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 20, frame.height > 20 else { return nil }
            let name = w[kCGWindowName as String] as? String ?? ""
            guard name != "Décor", (w[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return Window(id: w[kCGWindowNumber as String] as? Int ?? 0, layer: w[kCGWindowLayer as String] as? Int ?? 0,
                          frame: frame, name: name)
        }
    }

    static func film(pid: pid_t, to url: URL, seconds: Double, bar: CGRect?) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { fail("pas d'écran") }
        guard content.applications.contains(where: { $0.processID == pid }) else { fail("app \(pid) introuvable") }
        // Toutes les fenêtres des autres, même sans app (la barre des menus et son voyant d'enregistrement),
        // sauf l'icône de Brasseur dans la barre, qui appartient au Centre de contrôle. Les fenêtres que l'app
        // ouvrira (menus) n'existent pas encore : elles seront filmées.
        let isBar: (SCWindow) -> Bool = { w in
            guard let bar else { return false }
            return w.windowLayer == Int(CGWindowLevelForKey(.statusWindow)) && abs(w.frame.minX - bar.minX) < 2 && abs(w.frame.width - bar.width) < 2
        }
        if bar != nil && !content.windows.contains(where: isBar) { FileHandle.standardError.write(Data("icône de la barre introuvable\n".utf8)) }
        func filter(_ windows: [SCWindow]) -> SCContentFilter {
            SCContentFilter(display: display, excludingWindows: windows.filter { $0.owningApplication?.processID != pid && !isBar($0) })
        }

        let scale = Int(NSScreen.main?.backingScaleFactor ?? 2)
        let config = SCStreamConfiguration()
        config.width = display.width * scale
        config.height = display.height * scale
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 8
        config.showsCursor = true
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: config.width,
            AVVideoHeightKey: config.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 90_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        writer.startWriting()

        let recorder = Recorder(writer: writer, input: input)
        let stream = SCStream(filter: filter(content.windows), configuration: config, delegate: nil)
        try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: DispatchQueue(label: "tournage"))
        let started = Date()
        try await stream.startCapture()
        // macOS ajoute ses voyants d'enregistrement (Window Server, Centre de contrôle) une fois le tournage lancé :
        // on les retire, puis la scène peut commencer. Le début de la vidéo est coupé à l'encodage.
        try? await Task.sleep(for: .seconds(1.2))
        if let fresh = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
            try await stream.updateContentFilter(filter(fresh.windows))
        }
        try? await Task.sleep(for: .seconds(0.2))
        print(String(format: "DECALAGE %.3f", Date().timeIntervalSince(started)))
        print(String(format: "DEBUT %.3f", Date().timeIntervalSince1970))
        fflush(stdout)

        // Le rectangle occupé par les fenêtres de l'app pendant le tournage : le cadre de la vidéo.
        var frame = bar ?? .null
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            for w in windows(of: pid) { frame = frame.union(w.frame) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        try await stream.stopCapture()
        // ScreenCaptureKit n'envoie une image que quand l'écran change : la dernière dure jusqu'à la fin.
        input.markAsFinished()
        writer.endSession(atSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
        await writer.finishWriting()
        if writer.status != .completed { fail("vidéo non écrite : \(String(describing: writer.error))") }
        print("CADRE \(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height))")
        print("ECHELLE \(scale)")
    }
}

final class Recorder: NSObject, SCStreamOutput, @unchecked Sendable {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    private var started = false

    init(writer: AVAssetWriter, input: AVAssetWriterInput) {
        self.writer = writer
        self.input = input
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
        if !started {
            writer.startSession(atSourceTime: buffer.presentationTimeStamp)
            started = true
        }
        if input.isReadyForMoreMediaData { input.append(buffer) }
    }
}
