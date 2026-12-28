import Foundation
import IOKit
import CoreGraphics

/// DDC/CI : le protocole par lequel un moniteur externe accepte qu'on règle
/// son rétroéclairage depuis l'ordinateur (c'est ce que font ses boutons, mais
/// par le câble). macOS ne l'expose pas : les touches de luminosité du clavier
/// ne pilotent que l'écran du MacBook et les écrans Apple.
///
/// Sur Apple Silicon, le bus I2C de chaque sortie vidéo passe par
/// `IOAVService`, une API privée d'IOKit. Les symboles sont résolus à
/// l'exécution (`dlsym`) : s'ils manquent (Mac Intel, futur macOS), `discover`
/// renvoie simplement une liste vide et l'appelant se rabat sur
/// l'assombrissement logiciel.
///
/// Limites connues, les mêmes que pour toutes les apps qui font du DDC : la
/// sortie HDMI intégrée de certains Mac ne le relaie pas, pas plus que
/// DisplayLink, la plupart des docks bas de gamme et les téléviseurs.
enum DDC {
    private typealias CreateFunction = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias TransferFunction = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private struct Functions {
        let create: CreateFunction
        let read: TransferFunction
        let write: TransferFunction
    }

    private static let functions: Functions? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let create = dlsym(handle, "IOAVServiceCreateWithService"),
              let read = dlsym(handle, "IOAVServiceReadI2C"),
              let write = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return Functions(
            create: unsafeBitCast(create, to: CreateFunction.self),
            read: unsafeBitCast(read, to: TransferFunction.self),
            write: unsafeBitCast(write, to: TransferFunction.self)
        )
    }()

    /// Adresse I2C du moniteur (7 bits) et adresse de données DDC/CI.
    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51
    /// Code VCP de la luminosité (MCCS).
    private static let brightnessCode: UInt8 = 0x10

    /// Une sortie vidéo externe qui parle I2C, avec ce que le registre sait du
    /// moniteur branché dessus (pour le rapprocher d'un `CGDirectDisplayID`).
    ///
    /// `@unchecked Sendable` : l'objet IOKit n'est touché que depuis la file
    /// série de `DisplayBrightnessController`.
    final class Service: @unchecked Sendable {
        private let service: CFTypeRef
        let vendor: UInt32?
        let model: UInt32?
        let serial: UInt32?
        let name: String?

        fileprivate init(service: CFTypeRef, vendor: UInt32?, model: UInt32?, serial: UInt32?, name: String?) {
            self.service = service
            self.vendor = vendor
            self.model = model
            self.serial = serial
            self.name = name
        }

        /// Luminosité courante et maximale (souvent 100), ou nil si le
        /// moniteur ne répond pas. Bloquant : ~70 ms au mieux.
        func readBrightness() -> (current: UInt16, max: UInt16)? {
            guard let functions = DDC.functions else { return nil }
            var packet: [UInt8] = [0x82, 0x01, DDC.brightnessCode, 0]
            packet[3] = DDC.checksum(0x6E, packet, upTo: 2)
            var reply = [UInt8](repeating: 0, count: 11)
            for _ in 0..<4 {
                usleep(10_000)
                guard functions.write(service, DDC.chipAddress, DDC.dataAddress, &packet, UInt32(packet.count)) == KERN_SUCCESS else {
                    usleep(20_000)
                    continue
                }
                usleep(50_000)
                if functions.read(service, DDC.chipAddress, 0, &reply, UInt32(reply.count)) == KERN_SUCCESS,
                   DDC.checksum(0x50, reply, upTo: reply.count - 2) == reply[reply.count - 1],
                   reply[4] == DDC.brightnessCode {
                    let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
                    let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
                    guard maximum > 0 else { return nil }
                    return (min(current, maximum), maximum)
                }
                usleep(20_000)
            }
            return nil
        }

        /// Écrit la luminosité. Envoyée deux fois : certains moniteurs ratent
        /// la première trame quand ils sortent de veille I2C.
        @discardableResult
        func writeBrightness(_ value: UInt16) -> Bool {
            guard let functions = DDC.functions else { return false }
            var packet: [UInt8] = [0x84, 0x03, DDC.brightnessCode, UInt8(value >> 8), UInt8(value & 0xFF), 0]
            packet[5] = DDC.checksum(0x6E ^ UInt8(DDC.dataAddress), packet, upTo: 4)
            var success = false
            for _ in 0..<2 {
                usleep(10_000)
                if functions.write(service, DDC.chipAddress, DDC.dataAddress, &packet, UInt32(packet.count)) == KERN_SUCCESS {
                    success = true
                }
            }
            return success
        }
    }

    private static func checksum(_ seed: UInt8, _ data: [UInt8], upTo end: Int) -> UInt8 {
        var value = seed
        for index in 0...end { value ^= data[index] }
        return value
    }

    /// Parcourt le registre IOKit. L'ordre fait foi : chaque framebuffer
    /// (`IOMobileFramebufferShim` / `AppleCLCD2`) décrit le moniteur branché,
    /// et le `DCPAVServiceProxy` qui le suit est sa sortie vidéo.
    static func discover() -> [Service] {
        guard let functions else { return [] }
        var iterator = io_iterator_t()
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard IORegistryEntryCreateIterator(
            root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var services: [Service] = []
        var product: [String: Any] = [:]
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            var buffer = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(entry, &buffer) == KERN_SUCCESS else { continue }
            let name = String(cString: buffer)

            if name.contains("IOMobileFramebufferShim") || name.contains("AppleCLCD2") {
                let attributes = property(entry, "DisplayAttributes") as? [String: Any]
                product = attributes?["ProductAttributes"] as? [String: Any] ?? [:]
            } else if name == "DCPAVServiceProxy" {
                defer { product = [:] }
                guard property(entry, "Location") as? String == "External",
                      let service = functions.create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
                services.append(Service(
                    service: service,
                    vendor: (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value,
                    model: (product["ProductID"] as? NSNumber)?.uint32Value,
                    serial: (product["SerialNumber"] as? NSNumber)?.uint32Value,
                    name: product["ProductName"] as? String
                ))
            }
        }
        return services
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// Ce qu'on sait d'un écran côté CoreGraphics, pour le rapprochement.
    struct Target: Sendable {
        let id: CGDirectDisplayID
        let vendor: UInt32
        let model: UInt32
        let serial: UInt32
        let name: String
    }

    /// Associe chaque écran externe à sa sortie vidéo. Un seul écran et une
    /// seule sortie : pas de question à se poser. Sinon, au meilleur score
    /// (fabricant, modèle, numéro de série, nom), chaque sortie ne servant
    /// qu'une fois ; deux moniteurs strictement identiques sans numéro de
    /// série restent indiscernables et sont pris dans l'ordre.
    static func match(_ targets: [Target], with services: [Service]) -> [CGDirectDisplayID: Service] {
        if targets.count == 1, services.count == 1 {
            return [targets[0].id: services[0]]
        }
        var remaining = services
        var result: [CGDirectDisplayID: Service] = [:]
        for target in targets {
            let scored = remaining.enumerated().map { index, service -> (index: Int, score: Int) in
                var score = 0
                if let vendor = service.vendor, vendor == target.vendor { score += 2 }
                if let model = service.model, model == target.model { score += 2 }
                if let serial = service.serial, serial != 0, serial == target.serial { score += 3 }
                if let name = service.name, !name.isEmpty, name == target.name { score += 1 }
                return (index, score)
            }
            guard let best = scored.max(by: { $0.score < $1.score }), best.score > 0 else { continue }
            result[target.id] = remaining.remove(at: best.index)
        }
        return result
    }
}
