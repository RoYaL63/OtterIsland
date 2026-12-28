import AppKit

/// Panneau transparent qui vit au-dessus de la barre de menus, collé à l'encoche.
/// Il ne devient jamais main, et key seulement quand `allowsKey` le permet
/// (onglet Pense-bête, pour écrire) : ailleurs il ne doit pas voler la saisie
/// à l'app active, le presse-papier colle là où l'on était.
final class NotchWindow: NSPanel {
    /// Autorise la saisie au clavier. Allumé par l'onglet Pense-bête tant
    /// qu'il est affiché (`KeyboardLease`), éteint partout ailleurs.
    var allowsKey = false
    /// Pendant qu'on rend le clavier, la fenêtre disparaît un instant : les
    /// « sortie du pointeur » qui en découlent sont fausses et ignorées.
    private var ignoreMouseExitUntil = Date.distantPast

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovableByWindowBackground = false
        isMovable = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        hidesOnDeactivate = false
        // La vue SwiftUI reçoit le survol et les clics sur ses zones opaques.
        ignoresMouseEvents = false
        // Même autorisée, l'île ne prend le clavier que sur un clic dans un
        // champ de texte, pas sur n'importe quel bouton.
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Rend le clavier à l'app d'où l'on vient. Une fenêtre non activante ne
    /// lâche la saisie qu'en quittant l'écran : elle se cache et réapparaît
    /// aussitôt (même approche que le fork Bento).
    func releaseKeyboard() {
        allowsKey = false
        guard isKeyWindow, isVisible else { return }
        ignoreMouseExitUntil = Date().addingTimeInterval(0.3)
        orderOut(nil)
        orderFrontRegardless()
    }

    override func sendEvent(_ event: NSEvent) {
        // Sans ça, quitter le Pense-bête pour un autre onglet replierait
        // l'île : elle croirait que le pointeur vient de sortir. Une vraie
        // sortie pendant ces 0,3 s est rattrapée par le suivi souris du
        // contrôleur.
        if event.type == .mouseExited, Date() < ignoreMouseExitUntil { return }
        super.sendEvent(event)
    }
}
