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
    fileprivate let element: AXUIElement
}

/// Lit les icônes de la barre des menus par l'Accessibilité, et dit lesquelles
/// macOS a cachées.
///
/// Pourquoi l'Accessibilité : depuis macOS 26, les icônes ne sont plus des
/// fenêtres que `CGWindowList` saurait énumérer (un seul processus dessine
/// toute la barre). Chaque app expose en revanche ses icônes dans
/// `AXExtrasMenuBar`, avec leur position, et accepte qu'on « appuie » dessus.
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
        let apps = NSWorkspace.shared.runningApplications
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
                       displays: displays)
    }

    /// Lecture complète. Bloquante (un aller-retour par app) : à appeler hors
    /// du fil principal. Les apps sont interrogées en parallèle, et une app
    /// figée est abandonnée après `timeout`.
    static func scan(_ context: Context) -> Report {
        let timeout: Float = 0.35
        let menusMaxX = appMenusMaxX(pid: context.frontPID, timeout: timeout)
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
                let name = [string(child, kAXDescriptionAttribute), string(child, kAXTitleAttribute), app.name]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? app.name
                let verdict = judge(frame, displays: context.displays, menusMaxX: menusMaxX)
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

        // De gauche à droite, comme dans la barre ; les icônes hors écran d'abord.
        let items = collected.items.sorted { $0.frame.minX < $1.frame.minX }
        var lines = ["macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"]
        for display in context.displays {
            lines.append("écran \(Int(display.bounds.minX)),\(Int(display.bounds.minY)) \(Int(display.bounds.width))x\(Int(display.bounds.height)) encoche jusqu'à x=\(display.notchMaxX.map { String(Int($0)) } ?? "—")")
        }
        lines.append("menus de l'app jusqu'à x=\(menusMaxX.map { String(Int($0)) } ?? "—")")
        lines.append("\(context.apps.count) apps interrogées, \(items.count) icônes, dont \(items.filter(\.isHidden).count) cachées")
        lines.append(contentsOf: collected.notes.sorted())
        return Report(items: items, diagnostic: lines.joined(separator: "\n"))
    }

    /// Ouvre le menu de l'icône, comme un clic. Sans bloquer : certaines apps
    /// ne répondent à l'appel qu'une fois leur menu refermé.
    static func press(_ item: MenuBarExtra) {
        DispatchQueue.global(qos: .userInitiated).async {
            AXUIElementSetMessagingTimeout(item.element, 1.5)
            let result = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
            // Quelques icônes à vue sur mesure n'ont pas d'action « appuyer » :
            // si elles sont à l'écran, un vrai clic au même endroit fait l'affaire.
            if result == .actionUnsupported, !item.isHidden {
                click(at: CGPoint(x: item.frame.midX, y: item.frame.midY))
            }
        }
    }

    // MARK: Visibilité

    private struct Verdict {
        let isHidden: Bool
        let label: String
    }

    private static func judge(_ frame: CGRect, displays: [Display], menusMaxX: CGFloat?) -> Verdict {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let display = displays.first(where: { $0.bounds.contains(center) }) else {
            return Verdict(isHidden: true, label: "cachée (hors écran)")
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
