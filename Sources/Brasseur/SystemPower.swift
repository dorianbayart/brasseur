import Foundation
import IOKit

/// État de veille du Mac.
enum SystemPower {
    /// Faux pendant les courts réveils que macOS fait en veille pour son entretien (« dark wake ») :
    /// écran éteint, et le Mac se rendort au bout de quelques secondes, au milieu d'un téléchargement.
    /// Lu dans la propriété « System Capabilities » du noyau : sans le bit vidéo, c'est un réveil d'entretien.
    static var isFullyAwake: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("IOPMrootDomain"))
        guard root != 0 else { return true }
        defer { IOObjectRelease(root) }
        guard let value = IORegistryEntryCreateCFProperty(root, "System Capabilities" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber else { return true }
        let video: UInt32 = 0x2   // kIOPMCapabilityVideo
        return value.uint32Value & video != 0
    }
}
