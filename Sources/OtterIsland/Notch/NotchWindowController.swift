import AppKit
import SwiftUI
import Combine

/// Crée le panneau, l'héberge une vue SwiftUI et le recale à chaque changement d'écran.
@MainActor
final class NotchWindowController {
    private let settings: OtterSettings
    let viewModel: NotchViewModel
    private var window: NotchWindow?
    private let gestures: GestureController
    private var clipboardHotKey: HotKey?
    /// Notification de capture en bas à droite de l'écran.
    private let screenshotToast: ScreenshotToastController

    /// Marge autour de l'encoche pour laisser respirer la carte étendue et la loutre.
    private let panelWidth: CGFloat = 720
    private let panelHeight: CGFloat = 340

    /// Suivi souris pour le clic-à-travers. Historique des trois approches :
    /// 1. Transparence SwiftUI seule → la zone invisible 720×340 bloquait des
    ///    clics destinés aux autres apps (bug d'origine).
    /// 2. `allowsHitTesting` déclaratif → un parent désactivé l'emporte sur ses
    ///    descendants, le survol mourait entièrement.
    /// 3. Redimensionnement dynamique du panneau AppKit → boucle de rétroaction
    ///    resize ↔ survol, plantage.
    /// Approche 4 (celle-ci) : la fenêtre garde sa taille fixe mais passe en
    /// `ignoresMouseEvents = true` quand l'encoche est repliée — le système
    /// route alors TOUS les événements aux fenêtres du dessous, garanti, sans
    /// dépendre de la transparence. Un timer léger (12 Hz, une comparaison de
    /// rect) surveille le pointeur : entré dans la zone encoche → on réactive
    /// les événements et on déplie. La fenêtre ne bouge jamais, le survol
    /// SwiftUI reste fonctionnel une fois dépliée.
    private var mouseTimer: Timer?
    /// Nombre de ticks consécutifs avec le pointeur ARRÊTÉ dans l'encoche.
    private var hoverTicks = 0
    /// Position du pointeur au tick précédent, pour distinguer « il s'arrête
    /// ici » de « il passe par là ».
    private var lastMouse: NSPoint = .zero
    /// Le pointeur est-il ressorti de la zone chaude depuis la dernière
    /// fermeture ? Tant que non, aucune réouverture n'est possible.
    private var hasExitedSinceClose = true
    /// État déplié du tick précédent, pour détecter la fermeture.
    private var wasExpanded = false
    /// Le repli automatique n'est « armé » qu'une fois le pointeur entré dans la
    /// carte étendue. Sinon une ouverture programmatique (raccourci presse-papier,
    /// verrouillage nettoyage) serait repliée au tick suivant, souris ailleurs.
    private var hoverArmed = false
    /// Pastilles 🦦 des écrans sans encoche où l'île n'est pas (mode « Tous les
    /// écrans »), par identifiant d'écran.
    private var handleWindows: [String: IslandHandleWindow] = [:]
    /// Écrans qui montrent une app en plein écran (voir `FullscreenDetector`).
    private var fullscreenScreens: Set<String> = []
    private var fullscreenTimer: Timer?
    /// État à partir duquel les onglets ont été posés pour la dernière fois :
    /// on ne les recrée que s'il change (la relecture tourne chaque seconde).
    private var fullscreenSignature = ""
    private var cancellables = Set<AnyCancellable>()

    init(settings: OtterSettings) {
        self.settings = settings
        let viewModel = NotchViewModel(settings: settings)
        self.viewModel = viewModel
        self.gestures = GestureController(viewModel: viewModel)
        self.screenshotToast = ScreenshotToastController(viewModel: viewModel, settings: settings)
        if settings.gestureControl {
            gestures.start()
        }
        if settings.clipboardEnabled {
            installClipboardHotKey(viewModel: viewModel)
        }
        // Plein écran : on relit l'état à chaque changement d'espace ou d'app
        // active (c'est là qu'il change), et une fois par seconde par sécurité.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFullscreenState() }
            }
        }
        let fullscreenTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateFullscreenState() }
        }
        RunLoop.main.add(fullscreenTimer, forMode: .common)
        self.fullscreenTimer = fullscreenTimer
        // Pendant un Live, l'île reste disponible : c'est elle qui porte la barre d'outils.
        viewModel.live.$isActive
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateFullscreenState() }
            .store(in: &cancellables)
        settings.$hideInFullscreen
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateFullscreenState() }
            .store(in: &cancellables)

        // Changer d'écran dans les réglages déplace l'île tout de suite. Le
        // `receive(on:)` laisse passer le didSet : @Published émet AVANT.
        Publishers.Merge(
            settings.$islandScreenMode.map { _ in () },
            settings.$islandFixedScreenID.map { _ in () }
        )
        .dropFirst(2)
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.showOnActiveScreen() }
        .store(in: &cancellables)
    }

    private func installClipboardHotKey(viewModel: NotchViewModel) {
        let hotKey = HotKey(
            keyCode: UInt32(settings.clipboardHotKeyCode),
            modifiers: UInt32(settings.clipboardHotKeyModifiers)
        ) { [weak viewModel] in
            MainActor.assumeIsolated {
                viewModel?.openClipboard()
            }
        }
        clipboardHotKey = hotKey
        settings.clipboardHotKeyRegistrationFailed = !hotKey.isRegistered
    }

    func showOnActiveScreen() {
        guard let screen = NotchMetrics.targetScreen(settings: settings) else { return }
        place(on: screen)
        startMouseTracking()
    }

    /// Pose l'île (repliée) sur un écran et remet à jour les pastilles 🦦.
    private func place(on screen: NSScreen) {
        let screenID = ScreenIdentifier.stableID(for: screen)
        let metrics = NotchMetrics.current(
            for: screen,
            widthOffset: CGFloat(settings.widthOffset(for: screenID))
        )
        viewModel.metrics = metrics
        viewModel.currentScreenID = screenID

        let rect = panelFrame(for: metrics)
        let win = window ?? makeWindow(rect: rect)
        win.setFrame(rect, display: true)
        win.orderFrontRegardless()
        window = win
        hoverTicks = 0
        refreshHandles()
        // L'île vient peut-être d'arriver sur un écran déjà en plein écran :
        // inutile d'attendre la prochaine relecture pour l'effacer.
        updateFullscreenState()
    }

    // MARK: Plein écran

    /// L'onglet de cet écran doit-il s'effacer ? Seulement si l'option est
    /// active, qu'une app y est en plein écran, et hors Live.
    private func isHiddenByFullscreen(_ screenID: String) -> Bool {
        settings.hideInFullscreen && !viewModel.live.isActive && fullscreenScreens.contains(screenID)
    }

    private func updateFullscreenState() {
        let current = settings.hideInFullscreen ? FullscreenDetector.screensInFullscreen() : []
        fullscreenScreens = current
        let signature = "\(current.sorted())|\(viewModel.live.isActive)|\(settings.hideInFullscreen)|\(viewModel.currentScreenID ?? "")"
        // L'île elle-même : seulement sur un écran sans encoche (une vraie
        // encoche reste noire sur un film, elle ne gêne pas).
        let hideIsland = viewModel.metrics?.hasRealNotch == false
            && viewModel.currentScreenID.map(isHiddenByFullscreen) == true
        if viewModel.fullscreenHidden != hideIsland { viewModel.fullscreenHidden = hideIsland }
        if signature != fullscreenSignature {
            fullscreenSignature = signature
            refreshHandles()
        }
    }

    /// Mode « Tous les écrans » : une pastille 🦦 sur chaque écran sans encoche,
    /// sauf celui qui porte déjà l'île. Les autres modes n'en affichent aucune.
    private func refreshHandles() {
        var wanted: [String: NSRect] = [:]
        if settings.islandScreenMode == .everyScreen {
            for screen in NSScreen.screens {
                let id = ScreenIdentifier.stableID(for: screen)
                guard id != viewModel.currentScreenID else { continue }
                let metrics = NotchMetrics.current(for: screen)
                guard !metrics.hasRealNotch else { continue }
                guard !isHiddenByFullscreen(id) else { continue }
                wanted[id] = metrics.notchRect
            }
        }
        for (id, win) in handleWindows where wanted[id] == nil {
            win.orderOut(nil)
            handleWindows[id] = nil
        }
        for (id, rect) in wanted {
            if let win = handleWindows[id], win.frame == rect { continue }
            handleWindows[id]?.orderOut(nil)
            let win = IslandHandleWindow(frame: rect)
            win.orderFrontRegardless()
            handleWindows[id] = win
        }
    }

    // MARK: Suivi souris / clic-à-travers

    /// Cadence du suivi souris. Partagée avec le calcul du temps d'arrêt exigé.
    private static let tickInterval: TimeInterval = 0.08

    private func startMouseTracking() {
        guard mouseTimer == nil else { return }
        // Timer planifié sur le main run loop → tire sur le main thread,
        // l'assumeIsolated est donc sûr (même schéma que HotKey).
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickMouse() }
        }
        // .common : continue de tirer pendant les drags et les menus.
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func tickMouse() {
        guard let window, let metrics = viewModel.metrics else { return }
        let mouse = NSEvent.mouseLocation
        defer { lastMouse = mouse }

        // Toute fermeture, d'où qu'elle vienne, ré-arme la garde : il faudra
        // ressortir de la zone avant de pouvoir rouvrir. Sans ça, un pointeur
        // resté sur l'encoche pendant que la carte se referme relance
        // immédiatement l'ouverture — l'île « clignote ».
        if wasExpanded && !viewModel.isExpanded {
            hasExitedSinceClose = false
            hoverTicks = 0
        }
        wasExpanded = viewModel.isExpanded

        if viewModel.isExpanded {
            setIgnoresMouse(false, on: window)
            let inside = expandedIslandRect(metrics).insetBy(dx: -12, dy: -12).contains(mouse)
            if inside {
                hoverArmed = true
            } else if hoverArmed {
                // Filet de sécurité : si le onHover SwiftUI a raté la sortie
                // (drag, animation), on replie dès que le pointeur est loin.
                hoverArmed = false
                hoverTicks = 0
                viewModel.setExpanded(false)
            }
            return
        }

        hoverArmed = false
        // Repliée : la fenêtre laisse tout passer. L'aperçu de capture vit
        // désormais dans son propre panneau (`ScreenshotToastController`).
        // Zone chaude prolongée AU-DESSUS du bord d'écran : pointeur plaqué en
        // haut, mouseLocation.y vaut maxY, que `contains` exclut (borne
        // supérieure ouverte). Plus d'élargissement latéral : la zone colle
        // désormais à l'encoche physique, elle ne déborde plus sur les onglets
        // du navigateur qui vivent juste à côté.
        // Modes « pointeur » et « tous les écrans » : repliée, l'île rejoint
        // l'écran où se trouve le pointeur. Jamais dépliée : elle ne doit pas
        // s'enfuir pendant qu'on s'en sert.
        if settings.islandScreenMode != .fixed,
           let screen = NotchMetrics.screenUnderPointer(),
           ScreenIdentifier.stableID(for: screen) != viewModel.currentScreenID {
            place(on: screen)
            return
        }

        // Plein écran sur un écran sans encoche : l'île n'est pas là. On ne
        // s'ouvre pas non plus au survol : le pointeur en haut de l'écran sert
        // à faire apparaître la barre des menus de macOS.
        if viewModel.fullscreenHidden {
            hoverTicks = 0
            setIgnoresMouse(true, on: window)
            return
        }

        let notch = viewModel.collapsedRect ?? metrics.notchRect
        let live = viewModel.live.isActive
        let hotZone = NSRect(
            x: notch.minX, y: notch.minY,
            width: notch.width, height: notch.height + 8
        )

        guard hotZone.contains(mouse) else {
            hasExitedSinceClose = true
            hoverTicks = 0
            setIgnoresMouse(true, on: window)
            return
        }

        // Sur un écran sans encoche, la pastille 🦦 se clique : la fenêtre accepte
        // la souris tant que le pointeur est dessus (elle ne masque rien d'autre,
        // la zone est celle de la pastille). Sur l'encoche physique, rien à cliquer.
        setIgnoresMouse(metrics.hasRealNotch, on: window)
        guard settings.hoverToOpen || live, hasExitedSinceClose else { return }

        // Le critère n'est pas « depuis combien de temps le pointeur est dans la
        // zone » mais « depuis combien de temps il y est IMMOBILE ». Traverser
        // l'encoche pour aller cliquer un onglet du navigateur remet le compteur
        // à zéro à chaque tick, quelle que soit la lenteur du geste ; s'arrêter
        // dessus, même une demi-seconde, ouvre. C'est la différence entre un
        // passage et une intention.
        // En Live, la barre d'outils vient vite (0,16 s dans l'encoche, même
        // en mouvement) : on vient la chercher exprès, en pleine démo. Pas
        // instantanément pour autant — un pointeur qui ne fait que traverser
        // l'encoche n'ouvre rien.
        if live {
            hoverTicks += 1
            guard hoverTicks >= 2 else { return }
            hoverTicks = 0
            hoverArmed = true
            setIgnoresMouse(false, on: window)
            viewModel.setExpanded(true)
            return
        }

        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        guard moved <= 4 else {
            hoverTicks = 0
            return
        }

        hoverTicks += 1
        let required = max(1, Int((settings.hoverOpenDelay / Self.tickInterval).rounded()))
        guard hoverTicks >= required else { return }

        hoverTicks = 0
        hoverArmed = true
        setIgnoresMouse(false, on: window)
        viewModel.setExpanded(true)
    }

    /// Évite de re-poser la même valeur 12 fois par seconde au window server.
    private func setIgnoresMouse(_ ignores: Bool, on window: NotchWindow) {
        if window.ignoresMouseEvents != ignores {
            window.ignoresMouseEvents = ignores
        }
    }

    /// Rect écran de la carte étendue (ancrée en haut au centre), même géométrie
    /// que l'île SwiftUI — voir NotchViewModel.expandedSize.
    private func expandedIslandRect(_ metrics: NotchMetrics) -> NSRect {
        let size = viewModel.expandedSize
        return NSRect(
            x: metrics.screenFrame.midX - size.width / 2,
            y: metrics.screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func panelFrame(for metrics: NotchMetrics) -> NSRect {
        let x = metrics.screenFrame.midX - panelWidth / 2
        let y = metrics.screenFrame.maxY - panelHeight
        return NSRect(x: x, y: y, width: panelWidth, height: panelHeight)
    }

    private func makeWindow(rect: NSRect) -> NotchWindow {
        let win = NotchWindow(contentRect: rect)
        let root = NotchRootView(viewModel: viewModel)
            .environmentObject(settings)
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: rect.size)
        host.autoresizingMask = [.width, .height]
        win.contentView = host
        return win
    }
}
