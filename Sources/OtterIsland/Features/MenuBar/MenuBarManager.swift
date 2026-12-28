import AppKit
import Combine
import SwiftUI

/// Quand montrer le point de la barre des menus.
enum MenuBarDotMode: String, CaseIterable, Identifiable {
    /// Seulement quand macOS cache des icônes.
    case automatic
    case always
    case never

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Quand la place manque"
        case .always: return "Toujours"
        case .never: return "Jamais"
        }
    }
}

/// Le point de la barre des menus : un clic déroule, juste en dessous, les
/// icônes que macOS a cachées. Il n'apparaît que lorsqu'il y en a (réglable).
///
/// Quand une app a un long menu (Chrome, Xcode…) et que l'encoche mange le
/// milieu de la barre, macOS cache SANS PRÉVENIR les icônes de droite qui ne
/// tiennent plus : elles existent toujours, mais on ne peut plus les atteindre.
///
///     Fichier  Édition  …   ▓encoche▓   [icônes visibles]  🦦  [système]  ●
///                                                                         │
///                                   ╭──────────────────────┴─╮
///                                   │ Icônes cachées  ◻ ◻ ◻ ⋯ │
///                                   ╰────────────────────────╯
///
/// La rangée montre l'icône de l'app propriétaire de chaque icône cachée ; un
/// clic ouvre son menu. Tout passe par l'Accessibilité (`MenuBarScanner`).
///
/// Auparavant, ce module pliait la barre à la manière de Hidden Bar : une
/// flèche et un trait │, et un séparateur de 10 000 pt qui poussait hors de
/// l'écran les icônes rangées à sa gauche. Il fallait tout ranger à la main,
/// et ce qu'on faisait réapparaître retombait aussitôt sous l'encoche.
@MainActor
final class MenuBarManager: NSObject {
    private let settings: OtterSettings
    private var dotItem: NSStatusItem?
    private let strip = MenuBarStripController()
    private var cancellables = Set<AnyCancellable>()
    private var watchers = Set<AnyCancellable>()
    /// Dernière fois que la barre débordait : le point ne s'efface qu'un moment
    /// après, pour que passer d'une app à l'autre ne fasse pas danser la barre.
    private var lastOverflow = Date.distantPast
    private var isChecking = false

    private static let lingering: TimeInterval = 10

    /// La loutre appartient à `AppDelegate` : il dit si elle est cachée, et
    /// ouvre son menu.
    var isOtterHidden: () -> Bool = { false }
    var onOpenOtter: () -> Void = {}

    init(settings: OtterSettings) {
        self.settings = settings
        super.init()
        strip.model.onPress = { [weak self] item in self?.press(item) }
        strip.model.onRequestPermission = { [weak self] in
            // La demande de macOS s'ouvre dans les Réglages Système : on
            // referme pour ne pas rester par-dessus.
            self?.strip.close()
            Paster.ensureAccessibility()
        }
        strip.onClose = { [weak self] in self?.refreshDot() }
    }

    func start() {
        settings.$menuBarDot
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in self?.apply(mode) }
            .store(in: &cancellables)
        // Le point suit l'allure de la loutre (verre, contour, couleur) et,
        // en couleur, l'accent choisi.
        OtterAppearance.shared.$revision.map { _ in () }
            .merge(with: OtterAppearance.shared.$menuBarIcon.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.refreshDot() }
            .store(in: &cancellables)
    }

    private func apply(_ mode: MenuBarDotMode) {
        watchers.removeAll()
        switch mode {
        case .always:
            install()
        case .never:
            uninstall()
        case .automatic:
            uninstall()
            watch()
        }
    }

    // MARK: Surveillance

    /// La place change quand on change d'app (menus plus ou moins longs), quand
    /// une app se lance ou se ferme, et quand l'écran change.
    private func watch() {
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [AnyPublisher<Void, Never>] = [
            workspace.publisher(for: NSWorkspace.didActivateApplicationNotification).map { _ in () }.eraseToAnyPublisher(),
            workspace.publisher(for: NSWorkspace.didLaunchApplicationNotification).map { _ in () }.eraseToAnyPublisher(),
            workspace.publisher(for: NSWorkspace.didTerminateApplicationNotification).map { _ in () }.eraseToAnyPublisher(),
            workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification).map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher(),
            Just(()).eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(events)
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] in self?.check() }
            .store(in: &watchers)
        // Une app peut aussi ajouter une icône sans prévenir. Seulement là où
        // la question ne coûte rien (voir `isOverflowing`).
        guard MenuBarScanner.signalsOverflow else { return }
        Timer.publish(every: 15, tolerance: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.check() }
            .store(in: &watchers)
    }

    private func check() {
        guard settings.menuBarDot == .automatic, !isChecking, Paster.hasAccessibility else { return }
        isChecking = true
        let context = MenuBarScanner.currentContext()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let isOverflowing = MenuBarScanner.isOverflowing(context)
            Task { @MainActor [weak self] in self?.update(isOverflowing: isOverflowing) }
        }
    }

    private func update(isOverflowing: Bool) {
        isChecking = false
        guard settings.menuBarDot == .automatic else { return }
        if isOverflowing {
            lastOverflow = Date()
            install()
        } else if dotItem != nil {
            if Date().timeIntervalSince(lastOverflow) >= Self.lingering, !strip.isVisible {
                uninstall()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.lingering) { [weak self] in self?.check() }
            }
        }
    }

    // MARK: Mise en place

    private func install() {
        guard dotItem == nil else { return }
        // macOS cache d'abord les icônes les plus à gauche, et c'est là qu'il
        // place une nouvelle venue : le point serait le premier à disparaître.
        // On le demande donc tout à droite, sauf si l'utilisateur l'a déplacé.
        // macOS oublie la place d'une icône retirée : on la garde nous-mêmes.
        let defaults = UserDefaults.standard
        defaults.set(defaults.object(forKey: Self.savedPositionKey) as? Double ?? 1, forKey: Self.positionKey)
        let item = NSStatusBar.system.statusItem(withLength: 22)
        item.autosaveName = Self.autosaveName
        item.button?.target = self
        item.button?.action = #selector(dotClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        dotItem = item
        refreshDot()
    }

    private func uninstall() {
        strip.close()
        guard let dotItem else { return }
        let defaults = UserDefaults.standard
        if let position = defaults.object(forKey: Self.positionKey) as? Double {
            defaults.set(position, forKey: Self.savedPositionKey)
        }
        NSStatusBar.system.removeStatusItem(dotItem)
        self.dotItem = nil
    }

    private static let autosaveName = "OtterIslandMenuBarDot"
    /// Clé où macOS lit et note la place d'une icône (distance au bord droit).
    private static let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
    private static let savedPositionKey = "menuBarDotPosition"

    private func refreshDot() {
        guard let button = dotItem?.button else { return }
        let isOpen = strip.isVisible
        let inColor = OtterAppearance.shared.menuBarIcon == .color
        button.image = Self.dotImage(color: inColor ? NSColor(Otter.accent) : nil, isOpen: isOpen)
        button.setAccessibilityLabel(isOpen ? "Refermer les icônes cachées" : "Afficher les icônes cachées")
        button.toolTip = "Icônes cachées de la barre des menus (clic droit : mode d'emploi)"
    }

    /// Un point plein ; ouvert, une cible (point dans un anneau). Sans couleur,
    /// c'est une image « modèle », que macOS peint comme les icônes voisines.
    private static func dotImage(color: NSColor?, isOpen: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let diameter: CGFloat = isOpen ? 5 : 9
            let color = color ?? .black
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2,
                                        width: diameter, height: diameter)).fill()
            if isOpen {
                color.setStroke()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 3.5, dy: 3.5))
                ring.lineWidth = 1.5
                ring.stroke()
            }
            return true
        }
        image.isTemplate = color == nil
        return image
    }

    // MARK: Ouvrir / refermer

    @objc private func dotClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            toggle()
        }
    }

    /// Bascule depuis le point, l'île ou le menu de la loutre.
    func toggle() {
        guard settings.menuBarDot != .never else { return }
        if strip.isVisible { strip.close() } else { open() }
    }

    private func open() {
        // Sous le point quand il est à l'écran ; sinon (point lui-même caché
        // par macOS, ouverture depuis l'île) contre le bord droit de l'écran
        // où se trouve le pointeur.
        let dotWindow = dotItem?.button?.window.flatMap { $0.occlusionState.contains(.visible) ? $0 : nil }
        let dotScreen = dotWindow?.screen
        let mouse = NSEvent.mouseLocation
        let screen = dotScreen
            ?? NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
        guard let screen else { return }
        let isTrusted = Paster.hasAccessibility
        // La lecture précédente reste affichée le temps de la nouvelle : la
        // rangée ne clignote pas à chaque ouverture.
        if !isTrusted {
            strip.model.phase = .needsPermission
        } else if strip.model.items.isEmpty {
            strip.model.phase = .loading
        }
        strip.show(anchorMaxX: dotScreen == nil ? nil : dotWindow?.frame.maxX,
                   on: screen, autoCloseAfter: settings.menuBarAutoCollapseDelay)
        refreshDot()

        guard isTrusted else { return }
        scan { [weak self] report in
            guard let self else { return }
            let items = (self.isOtterHidden() ? [.hiddenOtter()] : []) + report.items
            // Rien de caché : autant montrer toute la barre qu'une ligne vide.
            self.strip.model.showsAll = !items.contains(where: \.isHidden)
            self.strip.model.items = items
            self.strip.model.icons = Self.icons(for: items)
            self.strip.model.phase = .ready
        }
    }

    private func scan(then apply: @escaping @MainActor @Sendable (MenuBarScanner.Report) -> Void) {
        let context = MenuBarScanner.currentContext()
        DispatchQueue.global(qos: .userInitiated).async {
            let report = MenuBarScanner.scan(context)
            Task { @MainActor in apply(report) }
        }
    }

    private static func icons(for items: [MenuBarExtra]) -> [pid_t: NSImage] {
        var icons: [pid_t: NSImage] = [:]
        for pid in Set(items.map(\.pid)) {
            icons[pid] = NSRunningApplication(processIdentifier: pid)?.icon
        }
        return icons
    }

    private func press(_ item: MenuBarExtra) {
        // On referme d'abord : le menu de l'icône doit s'ouvrir sans la rangée
        // par-dessus.
        strip.close()
        if item.pid == ProcessInfo.processInfo.processIdentifier {
            onOpenOtter()
        } else {
            MenuBarScanner.press(item)
        }
    }

    // MARK: Clic droit

    private func showContextMenu() {
        guard let button = dotItem?.button, let event = NSApp.currentEvent else { return }
        let menu = NSMenu()
        for (title, action) in [("Mode d'emploi…", #selector(showHelp)),
                                ("Copier le diagnostic", #selector(copyDiagnostic))] {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
        }
        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "Icônes cachées de la barre des menus"
        alert.informativeText = """
        Quand il n'y a plus de place dans la barre, macOS cache des icônes et le point apparaît. Clique dessus : elles s'affichent toutes sur une ligne, juste en dessous. Un clic sur l'une d'elles ouvre son menu ; le bouton ⋯ montre toutes les icônes.

        Le point se place tout à droite pour ne jamais être caché lui-même. Tu peux le déplacer en maintenant ⌘.
        """
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Le relevé de la dernière lecture (positions, verdict pour chaque
    /// icône), à joindre à un signalement quand une icône manque à la rangée.
    @objc private func copyDiagnostic() {
        guard Paster.hasAccessibility else {
            Self.copy("Accessibilité non autorisée : aucune icône lisible.")
            return
        }
        scan { report in Self.copy(report.diagnostic) }
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
