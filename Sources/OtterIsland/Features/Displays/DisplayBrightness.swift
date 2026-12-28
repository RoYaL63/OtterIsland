import AppKit
import CoreGraphics

/// Un écran branché et sa luminosité, tels que l'île les affiche.
struct DisplayLevel: Identifiable, Equatable {
    /// Comment la luminosité de cet écran se règle.
    enum Method: Equatable {
        /// Pas encore interrogé : le curseur attend la réponse du moniteur
        /// (une fraction de seconde) avant de se laisser régler.
        case pending
        /// Rétroéclairage piloté par macOS : écran du MacBook, écrans Apple.
        case native
        /// Rétroéclairage du moniteur, réglé par le câble (DDC/CI).
        case ddc
        /// Le moniteur ne répond pas : seule l'image est assombrie.
        case software
    }

    let id: CGDirectDisplayID
    let name: String
    let isBuiltIn: Bool
    var method: Method
    /// 0…1.
    var brightness: Double
}

/// Luminosité de CHAQUE écran, y compris le deuxième et le troisième, que les
/// touches du clavier ignorent.
///
/// Trois voies, essayées dans l'ordre :
/// 1. DisplayServices (framework privé) pour ce que macOS sait régler lui-même ;
/// 2. DDC/CI pour le rétroéclairage des moniteurs externes (voir `DDC`) ;
/// 3. à défaut, un assombrissement logiciel par la table gamma : il ne baisse
///    pas le rétroéclairage, mais il marche sur n'importe quel écran. macOS
///    rend les couleurs d'origine tout seul quand l'app se ferme.
///
/// Les échanges DDC sont lents (des dizaines de millisecondes) : ils vivent
/// sur une file série, jamais sur le fil principal. Le curseur affiche tout de
/// suite la valeur demandée et les écritures sont regroupées — pendant un
/// glissement, seule la dernière position part vers le moniteur.
@MainActor
final class DisplayBrightnessController: ObservableObject {
    @Published private(set) var displays: [DisplayLevel] = []

    private let queue = DispatchQueue(label: "com.otterwise.otterisland.ddc", qos: .userInitiated)
    private var services: [CGDirectDisplayID: DDC.Service] = [:]
    /// Valeur maximale annoncée par chaque moniteur DDC (100 le plus souvent).
    private var ddcMaximum: [CGDirectDisplayID: UInt16] = [:]
    /// Dernière valeur demandée, en attente d'envoi.
    private var pending: [CGDirectDisplayID: UInt16] = [:]
    private var writing: Set<CGDirectDisplayID> = []
    /// Dernier réglage fait ICI, par écran : un relevé arrivé juste après ne
    /// doit pas ramener le curseur en arrière sous le doigt.
    private var lastSet: [CGDirectDisplayID: Date] = [:]
    /// Niveaux de l'assombrissement logiciel et tables gamma d'origine.
    private var softwareLevels: [CGDirectDisplayID: Double] = [:]
    private var originalGamma: [CGDirectDisplayID: GammaTable] = [:]
    /// Écrans dont la sortie a déjà été cherchée : on ne reparcourt le
    /// registre que si la liste des écrans change.
    private var probed: Set<CGDirectDisplayID> = []
    private var isProbing = false
    private var pollTimer: Timer?

    private struct GammaTable {
        var red: [CGGammaValue]
        var green: [CGGammaValue]
        var blue: [CGGammaValue]
    }

    /// Plancher de l'assombrissement logiciel : en dessous, on ne voit plus le
    /// curseur pour remonter.
    private static let softwareFloor = 0.12

    init() {
        // Le contrôleur vit autant que l'app : l'observateur n'est jamais retiré.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    // MARK: Relevé

    /// À appeler quand le panneau s'affiche : relève tout, puis suit les
    /// changements faits ailleurs (touches du clavier, luminosité automatique).
    func startWatching() {
        refresh()
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshNative() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stopWatching() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func screensChanged() {
        // Un écran débranché puis rebranché change de sortie : on oublie tout
        // ce qui n'est plus là, et les tables gamma des écrans disparus.
        let present = Set(NSScreen.screens.compactMap(Self.displayID))
        services = services.filter { present.contains($0.key) }
        softwareLevels = softwareLevels.filter { present.contains($0.key) }
        originalGamma = originalGamma.filter { present.contains($0.key) }
        probed.removeAll()
        if pollTimer != nil { refresh() }
    }

    /// Relève la liste des écrans et leur luminosité.
    func refresh() {
        var levels: [DisplayLevel] = []
        var toProbe: [DDC.Target] = []
        for screen in NSScreen.screens {
            guard let id = Self.displayID(screen) else { continue }
            let builtIn = CGDisplayIsBuiltin(id) != 0
            // « Built-in Retina Display » ne tient pas dans la rangée, et
            // personne n'appelle son écran comme ça.
            let name = builtIn ? "Écran du Mac" : ScreenIdentifier.label(for: screen)
            let existing = displays.first { $0.id == id }
            if let native = DisplayServices.brightness(of: id) {
                levels.append(DisplayLevel(
                    id: id, name: name, isBuiltIn: builtIn, method: .native,
                    brightness: recentlySet(id) ? existing?.brightness ?? native : native
                ))
                continue
            }
            // En attendant la réponse du moniteur, on garde ce qu'on savait.
            levels.append(DisplayLevel(
                id: id, name: name, isBuiltIn: builtIn,
                method: existing?.method ?? .pending,
                brightness: existing?.brightness ?? softwareLevels[id] ?? 1
            ))
            toProbe.append(DDC.Target(
                id: id,
                vendor: CGDisplayVendorNumber(id),
                model: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id),
                name: screen.localizedName
            ))
        }
        displays = levels
        probe(toProbe)
    }

    /// Luminosité des écrans gérés par macOS : elle change sans nous.
    private func refreshNative() {
        for index in displays.indices where displays[index].method == .native {
            let id = displays[index].id
            guard !recentlySet(id), let value = DisplayServices.brightness(of: id) else { continue }
            if abs(displays[index].brightness - value) > 0.005 {
                displays[index].brightness = value
            }
        }
    }

    /// Cherche la sortie DDC des écrans externes et lit leur luminosité, hors
    /// du fil principal.
    private func probe(_ targets: [DDC.Target]) {
        guard !targets.isEmpty, !isProbing else { return }
        isProbing = true
        let known = services
        let needsDiscovery = targets.contains { !probed.contains($0.id) }
        queue.async { [weak self] in
            var matched = known
            if needsDiscovery {
                matched = DDC.match(targets, with: DDC.discover())
            }
            var readings: [CGDirectDisplayID: (current: UInt16, max: UInt16)] = [:]
            for target in targets {
                if let reading = matched[target.id]?.readBrightness() {
                    readings[target.id] = reading
                }
            }
            let found = matched
            let values = readings
            Task { @MainActor in
                self?.applyProbe(targets.map(\.id), services: found, readings: values)
            }
        }
    }

    private func applyProbe(
        _ ids: [CGDirectDisplayID],
        services found: [CGDirectDisplayID: DDC.Service],
        readings: [CGDirectDisplayID: (current: UInt16, max: UInt16)]
    ) {
        isProbing = false
        for id in ids {
            probed.insert(id)
            guard let index = displays.firstIndex(where: { $0.id == id }) else { continue }
            if let reading = readings[id], let service = found[id] {
                services[id] = service
                ddcMaximum[id] = reading.max
                displays[index].method = .ddc
                if !recentlySet(id) {
                    displays[index].brightness = Double(reading.current) / Double(reading.max)
                }
            } else if displays[index].method == .ddc, services[id] != nil {
                // Il a déjà répondu : une lecture ratée (moniteur en veille,
                // bus occupé) ne le déclasse pas. On garde la dernière valeur.
                continue
            } else {
                // Pas de réponse : la sortie ne relaie pas le DDC, ou le
                // moniteur ne le parle pas. Reste l'assombrissement logiciel.
                services[id] = nil
                displays[index].method = .software
                displays[index].brightness = softwareLevels[id] ?? 1
            }
        }
    }

    // MARK: Réglage

    func setBrightness(_ value: Double, for id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        let level = min(max(value, 0), 1)
        guard displays[index].method != .pending else { return }
        displays[index].brightness = level
        lastSet[id] = Date()
        switch displays[index].method {
        case .pending:
            break
        case .native:
            DisplayServices.setBrightness(level, of: id)
        case .ddc:
            let maximum = Double(ddcMaximum[id] ?? 100)
            pending[id] = UInt16((level * maximum).rounded())
            flush(id)
        case .software:
            applySoftware(level, to: id)
        }
    }

    /// Envoie la dernière valeur en attente ; une seule écriture en vol par
    /// écran, les positions intermédiaires d'un glissement sont sautées.
    private func flush(_ id: CGDirectDisplayID) {
        guard !writing.contains(id), let value = pending[id], let service = services[id] else { return }
        pending[id] = nil
        writing.insert(id)
        queue.async { [weak self] in
            service.writeBrightness(value)
            Task { @MainActor in
                self?.writing.remove(id)
                self?.flush(id)
            }
        }
    }

    private func recentlySet(_ id: CGDirectDisplayID) -> Bool {
        guard let date = lastSet[id] else { return false }
        return Date().timeIntervalSince(date) < 1.5
    }

    // MARK: Assombrissement logiciel

    private func applySoftware(_ level: Double, to id: CGDirectDisplayID) {
        softwareLevels[id] = level
        if originalGamma[id] == nil {
            originalGamma[id] = Self.readGamma(id)
        }
        guard let table = originalGamma[id] else { return }
        let factor = CGGammaValue(Self.softwareFloor + (1 - Self.softwareFloor) * level)
        var red = table.red.map { $0 * factor }
        var green = table.green.map { $0 * factor }
        var blue = table.blue.map { $0 * factor }
        CGSetDisplayTransferByTable(id, UInt32(red.count), &red, &green, &blue)
    }

    private static func readGamma(_ id: CGDirectDisplayID) -> GammaTable? {
        let capacity = 256
        var red = [CGGammaValue](repeating: 0, count: capacity)
        var green = [CGGammaValue](repeating: 0, count: capacity)
        var blue = [CGGammaValue](repeating: 0, count: capacity)
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, UInt32(capacity), &red, &green, &blue, &count) == .success,
              count > 1 else { return nil }
        let size = Int(count)
        return GammaTable(red: Array(red[..<size]), green: Array(green[..<size]), blue: Array(blue[..<size]))
    }

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// Luminosité des écrans que macOS sait régler lui-même (écran du MacBook,
/// Studio Display, anciens écrans Apple), via le framework privé
/// DisplayServices : c'est ce qu'appellent les touches du clavier. Résolu à
/// l'exécution ; absent, tout renvoie nil et on passe au DDC.
enum DisplayServices {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private struct Functions {
        let canChange: CanChange
        let get: Getter
        let set: Setter
    }

    private static let functions: Functions? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let canChange = dlsym(handle, "DisplayServicesCanChangeBrightness"),
              let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return Functions(
            canChange: unsafeBitCast(canChange, to: CanChange.self),
            get: unsafeBitCast(get, to: Getter.self),
            set: unsafeBitCast(set, to: Setter.self)
        )
    }()

    /// Luminosité 0…1, ou nil si macOS ne gère pas cet écran.
    static func brightness(of id: CGDirectDisplayID) -> Double? {
        guard let functions, functions.canChange(id) else { return nil }
        var value: Float = 0
        guard functions.get(id, &value) == 0 else { return nil }
        return Double(min(max(value, 0), 1))
    }

    static func setBrightness(_ value: Double, of id: CGDirectDisplayID) {
        guard let functions else { return }
        _ = functions.set(id, Float(value))
    }
}
