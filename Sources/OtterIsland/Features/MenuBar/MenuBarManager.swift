import AppKit
import Combine
import SwiftUI

/// Le point de la barre des menus : un clic déroule, juste en dessous, les
/// icônes que macOS a cachées.
///
/// Quand une app a un long menu (Chrome, Xcode…) et que l'encoche mange le
/// milieu de la barre, macOS cache SANS PRÉVENIR les icônes de droite qui ne
/// tiennent plus : elles existent toujours, mais on ne peut plus les atteindre.
///
///     Fichier  Édition  …   ▓encoche▓   [icônes visibles]  ●  🦦  [système]
///                                                          │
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
        settings.$menuBarManagerEnabled
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                if enabled { self?.install() } else { self?.uninstall() }
            }
            .store(in: &cancellables)
    }

    // MARK: Mise en place

    private func install() {
        guard dotItem == nil else { return }
        // Même nom d'enregistrement que l'ancienne flèche : le point reprend
        // la place que l'utilisateur lui avait donnée.
        let item = NSStatusBar.system.statusItem(withLength: 22)
        item.autosaveName = "OtterIslandMenuBarToggle"
        item.button?.target = self
        item.button?.action = #selector(dotClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        dotItem = item
        refreshDot()
    }

    private func uninstall() {
        strip.close()
        if let dotItem { NSStatusBar.system.removeStatusItem(dotItem) }
        dotItem = nil
    }

    private func refreshDot() {
        guard let button = dotItem?.button else { return }
        let isOpen = strip.isVisible
        button.image = Self.dotImage(color: NSColor(Otter.accent), isOpen: isOpen)
        button.setAccessibilityLabel(isOpen ? "Refermer les icônes cachées" : "Afficher les icônes cachées")
        button.toolTip = "Icônes cachées de la barre des menus (clic droit : mode d'emploi)"
    }

    /// Un point plein de la couleur d'accent : visible sur une barre claire
    /// comme sombre, là où une image « modèle » se fondrait parmi les autres.
    /// Ouvert, il devient une cible (point dans un anneau).
    private static func dotImage(color: NSColor, isOpen: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let diameter: CGFloat = isOpen ? 5 : 9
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
        image.isTemplate = false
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
        guard settings.menuBarManagerEnabled else { return }
        if strip.isVisible { strip.close() } else { open() }
    }

    private func open() {
        // Sous le point quand il est à l'écran ; sinon (point lui-même caché
        // par macOS, ouverture depuis l'île) contre le bord droit de l'écran
        // où se trouve le pointeur.
        let dotWindow = dotItem?.button?.window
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
            self?.strip.model.items = report.items
            self?.strip.model.icons = Self.icons(for: report.items)
            self?.strip.model.phase = .ready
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
        MenuBarScanner.press(item)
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
        Quand il n'y a plus de place à droite de l'encoche, macOS cache des icônes sans prévenir. Clique sur le point : elles s'affichent sur une ligne, juste en dessous. Un clic sur l'une d'elles ouvre son menu ; le bouton ⋯ montre toutes les icônes.

        Garde le point tout à droite (maintiens ⌘ et glisse-le) pour qu'il ne soit jamais caché lui-même.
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
