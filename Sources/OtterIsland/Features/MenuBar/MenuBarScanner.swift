import AppKit
import ApplicationServices

/// Une icône de la barre des menus qui appartient à une autre app.
struct MenuBarExtra: Identifiable, @unchecked Sendable {
    let id: String
    let pid: pid_t
    let bundleID: String
    /// Ce que l'icône annonce à VoiceOver, sinon le nom de son app.
    let name: String
    let identifier: String
    /// Cadre en coordonnées Quartz : origine en haut à gauche de l'écran principal.
    let frame: CGRect
    /// macOS ne l'affiche pas : sous l'encoche, sous les menus de l'app, ou hors de l'écran.
    let isHidden: Bool
    /// `AXUIElement` est un type CoreFoundation, utilisable depuis n'importe
    /// quel fil : d'où le `@unchecked Sendable` de la structure.
    ///
    /// `nil` pour une icône que macOS 27 a retirée de la barre : son app ne
    /// l'expose plus du tout, il faut d'abord la faire réapparaître (`reveal`).
    fileprivate let element: AXUIElement?
    /// Rang parmi les icônes cachées de la même app, pour la retrouver une
    /// fois réapparue.
    fileprivate let ordinal: Int

    fileprivate init(id: String, pid: pid_t, bundleID: String, name: String, identifier: String,
                     frame: CGRect, isHidden: Bool, element: AXUIElement?, ordinal: Int = 0) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.identifier = identifier
        self.frame = frame
        self.isHidden = isHidden
        self.element = element
        self.ordinal = ordinal
    }

    /// Notre propre loutre, quand macOS l'a cachée elle aussi : l'app la gère
    /// elle-même, sans passer par l'Accessibilité.
    static func hiddenOtter() -> MenuBarExtra {
        MenuBarExtra(id: "otter", pid: ProcessInfo.processInfo.processIdentifier,
                     bundleID: Bundle.main.bundleIdentifier ?? "", name: "OtterIsland", identifier: "",
                     frame: .zero, isHidden: true, element: nil)
    }
}

/// Lit les icônes de la barre des menus par l'Accessibilité, et dit lesquelles
/// macOS a cachées.
///
/// Pourquoi l'Accessibilité : depuis macOS 26, les icônes ne sont plus des
/// fenêtres que `CGWindowList` saurait énumérer (un seul processus dessine
/// toute la barre). Chaque app expose en revanche ses icônes dans
/// `AXExtrasMenuBar`, avec leur position, et accepte qu'on « appuie » dessus.
///
/// Depuis macOS 27, une icône qui ne tient plus disparaît de cette liste, et
/// macOS pose un chevron à gauche des icônes restantes. L'emplacement de
/// l'icône, lui, reste lisible chez `MenuBarAgent`, le processus qui dessine
/// la barre : c'est là qu'on retrouve à quelle app elle appartient.
enum MenuBarScanner {
    struct App: Sendable {
        let pid: pid_t
        let bundleID: String
        let name: String
    }

    struct Display: Sendable {
        /// Cadre Quartz de l'écran.
        let bounds: CGRect
        /// Bord droit de l'encoche : tout ce qui commence avant est caché.
        let notchMaxX: CGFloat?
    }

    /// Ce que le fil principal relève avant de lancer la lecture en arrière-plan.
    struct Context: Sendable {
        let apps: [App]
        let frontPID: pid_t?
        /// `MenuBarAgent`, qui dessine la barre depuis macOS 26.
        let agentPID: pid_t?
        let displays: [Display]
    }

    struct Report: Sendable {
        let items: [MenuBarExtra]
        /// Relevé lisible, pour le « Copier le diagnostic » du point.
        let diagnostic: String
    }

    @MainActor
    static func currentContext() -> Context {
        let own = ProcessInfo.processInfo.processIdentifier
        let running = NSWorkspace.shared.runningApplications
        let apps = running
            .filter { $0.processIdentifier != own && $0.processIdentifier > 0 && !$0.isTerminated }
            .map { App(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier ?? "", name: $0.localizedName ?? "") }
        let displays = NSScreen.screens.compactMap { screen -> Display? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let hasNotch = screen.safeAreaInsets.top > 0
            return Display(bounds: CGDisplayBounds(number),
                           notchMaxX: hasNotch ? screen.auxiliaryTopRightArea?.minX : nil)
        }
        return Context(apps: apps,
                       frontPID: NSWorkspace.shared.menuBarOwningApplication?.processIdentifier,
                       agentPID: running.first { $0.bundleIdentifier == agentBundleID }?.processIdentifier,
                       displays: displays)
    }

    /// macOS cache-t-il des icônes en ce moment ? Bloquant, hors du fil
    /// principal. Depuis macOS 27 une seule app est interrogée (quelques
    /// millisecondes) ; avant, il faut la lecture complète.
    static func isOverflowing(_ context: Context) -> Bool {
        if signalsOverflow { return overflow(agentPID: context.agentPID, timeout: 0.35) != nil }
        return scan(context).items.contains(where: \.isHidden)
    }

    /// macOS annonce lui-même le débordement par son chevron.
    static var signalsOverflow: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }

    /// Lecture complète. Bloquante (un aller-retour par app) : à appeler hors
    /// du fil principal. Les apps sont interrogées en parallèle, et une app
    /// figée est abandonnée après `timeout`.
    static func scan(_ context: Context) -> Report {
        let timeout: Float = 0.35
        let menusMaxX = appMenusMaxX(pid: context.frontPID, timeout: timeout)
        let overflow = overflow(agentPID: context.agentPID, timeout: timeout)
        let collected = Collected()

        DispatchQueue.concurrentPerform(iterations: context.apps.count) { index in
            let app = context.apps[index]
            let application = AXUIElementCreateApplication(app.pid)
            AXUIElementSetMessagingTimeout(application, timeout)
            guard let bar = element(application, "AXExtrasMenuBar") else { return }
            var found: [MenuBarExtra] = []
            var notes: [String] = []
            for (position, child) in menuBarItems(under: bar).enumerated() {
                guard let frame = rect(of: child) else { continue }
                let identifier = string(child, kAXIdentifierAttribute) ?? ""
                // Le chevron de macOS n'est pas une icône : le point le remplace.
                guard !identifier.hasPrefix(indicatorID) else { continue }
                let name = [string(child, kAXDescriptionAttribute), string(child, kAXTitleAttribute), app.name]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? app.name
                let verdict = judge(frame, displays: context.displays, menusMaxX: menusMaxX, overflow: overflow)
                notes.append("\(app.name) [\(identifier)] « \(name) » x=\(Int(frame.minX)) y=\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) → \(verdict.label)")
                // Largeur nulle : icône retirée par son app. Largeur démesurée :
                // le séparateur d'un autre outil de rangement.
                guard frame.width >= 2, frame.width <= 400 else { continue }
                found.append(MenuBarExtra(id: "\(app.pid)-\(identifier.isEmpty ? String(position) : identifier)-\(position)",
                                          pid: app.pid, bundleID: app.bundleID, name: name, identifier: identifier,
                                          frame: frame, isHidden: verdict.isHidden, element: child))
            }
            collected.add(found, notes)
        }

        if let overflow {
            let hidden = withdrawn(overflow, apps: context.apps, listed: collected.items)
            collected.add(hidden, hidden.map { "\($0.name) → cachée (retirée de la barre)" })
        }

        // De gauche à droite, comme dans la barre ; les icônes hors écran d'abord.
        // Celles que macOS a retirées sont empilées au même endroit : par nom.
        let items = collected.items.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        var lines = ["macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"]
        for display in context.displays {
            lines.append("écran \(Int(display.bounds.minX)),\(Int(display.bounds.minY)) \(Int(display.bounds.width))x\(Int(display.bounds.height)) encoche jusqu'à x=\(display.notchMaxX.map { String(Int($0)) } ?? "—")")
        }
        lines.append("menus de l'app jusqu'à x=\(menusMaxX.map { String(Int($0)) } ?? "—")")
        lines.append("chevron de macOS : \(overflow.map { "x=\(Int($0.indicatorMinX)), \($0.slots.count) emplacements cachés" } ?? "—")")
        lines.append("\(context.apps.count) apps interrogées, \(items.count) icônes, dont \(items.filter(\.isHidden).count) cachées")
        lines.append(contentsOf: collected.notes.sorted())
        return Report(items: items, diagnostic: lines.joined(separator: "\n"))
    }

    /// Ouvre le menu de l'icône, comme un clic. Sans bloquer : certaines apps
    /// ne répondent à l'appel qu'une fois leur menu refermé.
    static func press(_ item: MenuBarExtra) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let element = item.element ?? reveal(item) else {
                // Rien à presser : on passe au moins à l'app elle-même.
                NSRunningApplication(processIdentifier: item.pid)?.activate()
                return
            }
            AXUIElementSetMessagingTimeout(element, 1.5)
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            // Quelques icônes à vue sur mesure n'ont pas d'action « appuyer » :
            // si elles sont à l'écran, un vrai clic au même endroit fait l'affaire.
            if result == .actionUnsupported, !item.isHidden {
                click(at: CGPoint(x: item.frame.midX, y: item.frame.midY))
            }
        }
    }

    // MARK: Débordement (macOS 27)

    private static let agentBundleID = "com.apple.MenuBarAgent"
    /// Identifiant du chevron ; suivi de « -expanded » une fois déplié.
    private static let indicatorID = "menu-bar-overflow-indicator"

    /// `@unchecked Sendable` : comme `MenuBarExtra`, pour l'`AXUIElement`.
    private struct Overflow: @unchecked Sendable {
        struct Slot {
            let pid: pid_t
            let frame: CGRect
            /// Pour les icônes du système, toutes dessinées par `MenuBarAgent`.
            let identifier: String
            let label: String
        }

        let indicator: AXUIElement
        let isExpanded: Bool
        /// Tout ce qui se trouve à gauche du chevron est caché (ou, déplié,
        /// montré à la place des menus de l'app).
        let indicatorMinX: CGFloat
        let slots: [Slot]
    }

    /// `nil` quand tout tient : macOS retire alors son chevron.
    private static func overflow(agentPID: pid_t?, timeout: Float) -> Overflow? {
        guard let agentPID else { return nil }
        let agent = AXUIElementCreateApplication(agentPID)
        AXUIElementSetMessagingTimeout(agent, timeout)
        // `AXExtrasMenuBar` décrit la barre de l'écran actif ; chaque écran a
        // par ailleurs sa fenêtre, avec un groupe par emplacement.
        guard let bar = element(agent, "AXExtrasMenuBar"),
              let indicator = children(bar).first(where: { (string($0, kAXIdentifierAttribute) ?? "").hasPrefix(indicatorID) }),
              let frame = rect(of: indicator) else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let window = children(agent).first {
            string($0, kAXRoleAttribute) == kAXWindowRole && rect(of: $0)?.contains(center) == true
        }
        let slots = window.map(children)?.compactMap { group -> Overflow.Slot? in
            guard let slot = rect(of: group), slot.width >= 2, slot.minX < frame.minX,
                  let owner = children(group).first else { return nil }
            var pid: pid_t = 0
            guard AXUIElementGetPid(owner, &pid) == .success else { return nil }
            let detail = pid == agentPID ? menuBarItems(in: owner, depth: 0).first ?? owner : owner
            return Overflow.Slot(pid: pid, frame: slot,
                                 identifier: pid == agentPID ? string(detail, kAXIdentifierAttribute) ?? "" : "",
                                 label: pid == agentPID ? string(detail, kAXDescriptionAttribute) ?? "" : "")
        } ?? []
        return Overflow(indicator: indicator,
                        isExpanded: string(indicator, kAXIdentifierAttribute) != indicatorID,
                        indicatorMinX: frame.minX, slots: slots)
    }

    /// Les icônes que leur app n'expose plus : un emplacement caché sans icône
    /// correspondante dans ce qui a déjà été lu.
    private static func withdrawn(_ overflow: Overflow, apps: [App], listed: [MenuBarExtra]) -> [MenuBarExtra] {
        var alreadyListed: [pid_t: Int] = [:]
        for item in listed where item.frame.minX < overflow.indicatorMinX { alreadyListed[item.pid, default: 0] += 1 }
        let byPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var ranks: [pid_t: Int] = [:]
        return overflow.slots.compactMap { slot in
            // Une app absente de la liste : la nôtre, gérée à part.
            guard let app = byPID[slot.pid] else { return nil }
            let rank = ranks[slot.pid, default: 0]
            ranks[slot.pid] = rank + 1
            guard rank >= alreadyListed[slot.pid, default: 0] else { return nil }
            return MenuBarExtra(id: "\(slot.pid)-retirée-\(rank)", pid: slot.pid, bundleID: app.bundleID,
                                name: slot.label.isEmpty ? app.name : slot.label, identifier: slot.identifier,
                                frame: slot.frame, isHidden: true, element: nil, ordinal: rank)
        }
    }

    /// Fait réapparaître les icônes cachées, en dépliant le chevron de macOS,
    /// et rend l'élément à presser. Bloquant.
    private static func reveal(_ item: MenuBarExtra) -> AXUIElement? {
        let agentPID = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleID).first?.processIdentifier
        guard let overflow = overflow(agentPID: agentPID, timeout: 0.5) else {
            // Plus de débordement entre-temps : l'icône est revenue d'elle-même.
            return revealed(item, leftOf: .greatestFiniteMagnitude)
        }
        if !overflow.isExpanded {
            AXUIElementPerformAction(overflow.indicator, kAXPressAction as CFString)
        }
        // macOS anime le dépliage : on attend l'icône, une seconde au plus.
        for _ in 0..<20 {
            if let element = revealed(item, leftOf: overflow.indicatorMinX) { return element }
            usleep(50_000)
        }
        return nil
    }

    private static func revealed(_ item: MenuBarExtra, leftOf limit: CGFloat) -> AXUIElement? {
        let application = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(application, 0.35)
        guard let bar = element(application, "AXExtrasMenuBar") else { return nil }
        let candidates = menuBarItems(under: bar).filter { (rect(of: $0)?.minX ?? .infinity) < limit }
        if !item.identifier.isEmpty {
            return candidates.first { string($0, kAXIdentifierAttribute) == item.identifier }
        }
        return candidates.indices.contains(item.ordinal) ? candidates[item.ordinal] : nil
    }

    // MARK: Visibilité

    private struct Verdict {
        let isHidden: Bool
        let label: String
    }

    private static func judge(_ frame: CGRect, displays: [Display], menusMaxX: CGFloat?, overflow: Overflow?) -> Verdict {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let display = displays.first(where: { $0.bounds.contains(center) }) else {
            return Verdict(isHidden: true, label: "cachée (hors écran)")
        }
        if let overflow, frame.minX < overflow.indicatorMinX {
            return Verdict(isHidden: true, label: "cachée (chevron de macOS)")
        }
        if let notchMaxX = display.notchMaxX, frame.minX < notchMaxX - 1 {
            return Verdict(isHidden: true, label: "cachée (encoche)")
        }
        if let menusMaxX, display.bounds.contains(CGPoint(x: menusMaxX - 1, y: center.y)), frame.minX < menusMaxX {
            return Verdict(isHidden: true, label: "cachée (menus de l'app)")
        }
        return Verdict(isHidden: false, label: "visible")
    }

    /// Bord droit du dernier menu de l'app au premier plan (Fichier, Édition…) :
    /// macOS cache les icônes qui le chevaucheraient.
    private static func appMenusMaxX(pid: pid_t?, timeout: Float) -> CGFloat? {
        guard let pid else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, timeout)
        guard let bar = element(application, kAXMenuBarAttribute) else { return nil }
        return children(bar).compactMap { rect(of: $0)?.maxX }.max()
    }

    // MARK: Accessibilité, au plus court

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = copy(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// Les icônes d'une barre. Celles des apps sont des enfants directs ;
    /// celles du système (batterie, horloge, Centre de contrôle) sont chacune
    /// enveloppées dans un groupe, qu'il faut ouvrir pour trouver l'élément
    /// qui a un nom et qui accepte qu'on appuie dessus.
    private static func menuBarItems(under bar: AXUIElement) -> [AXUIElement] {
        children(bar).flatMap { child -> [AXUIElement] in
            let inner = menuBarItems(in: child, depth: 0)
            return inner.isEmpty ? [child] : inner
        }
    }

    private static func menuBarItems(in element: AXUIElement, depth: Int) -> [AXUIElement] {
        if string(element, kAXRoleAttribute) == kAXMenuBarItemRole { return [element] }
        guard depth < 3 else { return [] }
        return children(element).flatMap { menuBarItems(in: $0, depth: depth + 1) }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copy(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private static func rect(of element: AXUIElement) -> CGRect? {
        guard let position = copy(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = copy(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    private static func click(at point: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
    }

    /// Résultats des lectures parallèles, sous verrou.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var items: [MenuBarExtra] = []
        private(set) var notes: [String] = []

        func add(_ found: [MenuBarExtra], _ lines: [String]) {
            lock.lock()
            items.append(contentsOf: found)
            notes.append(contentsOf: lines)
            lock.unlock()
        }
    }
}

// MARK: Pictogrammes

extension MenuBarExtra {
    /// Les icônes du système vivent presque toutes dans deux ou trois
    /// processus sans icône d'app (Centre de contrôle…) : on leur donne un
    /// symbole d'après leur identifiant. `nil` pour une app normale, y compris
    /// d'Apple (Finder, Raccourcis…), dont on montre l'icône.
    var systemSymbol: String? {
        guard bundleID.hasPrefix("com.apple.") else { return nil }
        let key = (identifier + " " + bundleID + " " + name).lowercased()
        let table: [(String, String)] = [
            ("campo", "magnifyingglass"), ("wifi", "wifi"), ("wi-fi", "wifi"), ("bluetooth", "dot.radiowaves.left.and.right"), ("battery", "battery.75percent"),
            ("sound", "speaker.wave.2.fill"), ("volume", "speaker.wave.2.fill"), ("nowplaying", "play.circle"), ("now-playing", "play.circle"),
            ("focus", "moon.fill"), ("screenmirroring", "rectangle.on.rectangle"), ("airplay", "airplayvideo"),
            ("display", "display"), ("clock", "clock"), ("spotlight", "magnifyingglass"), ("siri", "waveform"),
            ("timemachine", "clock.arrow.circlepath"), ("vpn", "network"), ("user", "person.crop.circle"),
            ("textinput", "keyboard"), ("keyboard", "keyboard"), ("weather", "cloud.sun"),
            ("accessibility", "accessibility"), ("hearing", "ear"), ("stagemanager", "squares.leading.rectangle"),
            ("airdrop", "dot.radiowaves.up.forward"), ("screencapture", "record.circle"), ("controlcenter", "switch.2"),
            ("systemuiserver", "menubar.rectangle"),
        ]
        return table.first { key.contains($0.0) }?.1
    }
}
