import AppKit
import Combine

/// Monte la fenêtre d'encoche, un item de barre d'état, et garde les providers en vie.
/// Tout ici tourne sur le thread principal (AppKit, NSPanel) : @MainActor lève
/// l'ambiguïté d'isolation d'acteur avec NotchWindowController.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = OtterSettings()
    let updater = Updater()
    /// Onglet sur lequel s'ouvrent les réglages (voir `SettingsRouter`).
    let settingsRouter = SettingsRouter()
    private var notchController: NotchWindowController?
    private var clipboardWindow: ClipboardWindowController?
    private var aboutWindow: AboutWindowController?
    /// Créée à la demande, mais gardée : la fenêtre doit survivre à sa fermeture.
    private lazy var settingsWindow = SettingsWindowController(
        settings: settings,
        router: settingsRouter,
        updater: updater
    )
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    /// L'entrée de menu des mises à jour, gardée pour changer son libellé quand
    /// une version est disponible.
    private var updateMenuItem: NSMenuItem?
    private var cancellables = Set<AnyCancellable>()
    /// Point de la barre des menus qui déroule les icônes cachées.
    private lazy var menuBarManager = MenuBarManager(settings: settings)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Agent : ni Dock ni menu principal.
        NSApp.setActivationPolicy(.accessory)

        let controller = NotchWindowController(settings: settings)
        controller.showOnActiveScreen()
        notchController = controller
        clipboardWindow = ClipboardWindowController(clipboard: controller.viewModel.clipboard)

        setupStatusItem()
        // Après la loutre : le point vient se placer à sa gauche.
        menuBarManager.isOtterHidden = { [weak self] in self?.isStatusItemHidden ?? false }
        menuBarManager.onOpenOtter = { [weak self] in self?.openStatusMenuAtPointer() }
        menuBarManager.start()
        NotificationCenter.default.addObserver(forName: .otterToggleMenuBar, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuBarManager.toggle() }
        }

        // Proposition d'installation dans /Applications, au premier lancement
        // seulement. Après le montage de l'encoche : la boîte de dialogue est
        // modale, elle bloquerait la mise en place de la fenêtre.
        DispatchQueue.main.async {
            AppInstall.promptToInstallIfNeeded()
        }

        // Un seul appel GitHub au lancement. Le résultat ne doit PAS dormir dans
        // l'onglet Mise à jour : personne n'y va pour vérifier. Une pastille sur
        // la loutre et le libellé du menu portent la nouvelle jusqu'à la barre
        // des menus, là où l'utilisateur regarde.
        updater.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in self?.showUpdateAvailability(state) }
            .store(in: &cancellables)

        // Témoin du Live : un point rouge devant la loutre de la barre des
        // menus, là où il ne recouvre rien.
        controller.viewModel.live.$isActive
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] active in
                self?.isLive = active
                self?.refreshStatusTitle()
            }
            .store(in: &cancellables)

        if settings.autoCheckUpdates {
            updater.check()
        }

        // Repositionner quand l'agencement d'écran change (résolution, écran externe).
        // Une page des réglages demandée depuis l'île (« Choisir les assistants »…).
        NotificationCenter.default.addObserver(
            forName: .otterOpenSettings, object: nil, queue: .main
        ) { [weak self] note in
            guard let tab = note.object as? SettingsTab else { return }
            MainActor.assumeIsolated { self?.settingsWindow.show(tab: tab) }
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    /// Loutre de la barre de menus. Clic GAUCHE : le presse-papier s'ouvre
    /// directement dans l'encoche (l'usage n°1). Clic DROIT : le menu complet
    /// (presse-papier en fenêtre, à propos, réglages, quitter). On n'assigne
    /// PAS `item.menu`, sinon il s'ouvrirait sur les deux clics et le clic
    /// gauche perdrait son raccourci.
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let menu = NSMenu()
        menu.addItem(withTitle: "Presse-papier…", action: #selector(openClipboardWindow), keyEquivalent: "")
        menu.addItem(withTitle: "Démarrer / arrêter le Live (⌃⌥L)", action: #selector(toggleLive), keyEquivalent: "")
        menu.addItem(withTitle: "Personnaliser le Live…", action: #selector(customizeLive), keyEquivalent: "")
        menu.addItem(withTitle: "À propos d'OtterIsland…", action: #selector(openAbout), keyEquivalent: "")
        updateMenuItem = menu.addItem(
            withTitle: "Rechercher les mises à jour…",
            action: #selector(openUpdates),
            keyEquivalent: ""
        )
        menu.addItem(.separator())
        menu.addItem(withTitle: "Réglages OtterIsland…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter OtterIsland", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        for menuItem in menu.items where menuItem.action != #selector(NSApp.terminate(_:)) {
            menuItem.target = self
        }
        statusMenu = menu
        statusItem = item
        // Icône, rendu, ou accent (pour le rendu en couleur). Les `@Published`
        // émettent AVANT que la valeur ne change : `receive(on:)` reporte la
        // lecture au tour de boucle suivant, où elle est à jour.
        let appearance = OtterAppearance.shared
        appearance.$menuBarGlyph.map { _ in () }
            .merge(with: appearance.$menuBarIcon.map { _ in () }, appearance.$revision.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.refreshStatusIcon() }
            .store(in: &cancellables)
    }

    /// L'icône elle-même, choisie dans Réglages › Apparence : une image
    /// « modèle » que macOS colore comme les icônes voisines, sauf en couleur.
    private func refreshStatusIcon() {
        let appearance = OtterAppearance.shared
        statusItem?.button?.image = MenuBarArt.image(appearance.menuBarGlyph, style: appearance.menuBarIcon,
                                                     accent: NSColor(appearance.accent))
        refreshStatusTitle()
    }

    /// La loutre est-elle cachée par macOS ? Elle rejoint alors les autres
    /// icônes sous le point.
    private var isStatusItemHidden: Bool {
        guard let window = statusItem?.button?.window else { return false }
        return !window.occlusionState.contains(.visible)
    }

    /// Menu de la loutre ouvert au pointeur, quand elle-même n'est pas à l'écran.
    private func openStatusMenuAtPointer() {
        statusMenu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func statusItemClicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            if let button = statusItem?.button, let menu = statusMenu {
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
            }
        } else {
            // Clic gauche : presse-papier dans l'encoche, prêt à coller.
            notchController?.viewModel.openClipboard()
        }
    }

    @objc private func openAbout() {
        if aboutWindow == nil { aboutWindow = AboutWindowController() }
        aboutWindow?.show()
    }

    /// Ouvre les réglages SUR l'onglet Mise à jour, avec une vérification
    /// fraîche. L'onglet est choisi AVANT l'ouverture : la fenêtre de réglages
    /// n'existe pas encore la première fois, elle lit l'onglet à sa création.
    /// Sans ça, « Rechercher les mises à jour… » atterrissait sur Général et
    /// ne proposait donc jamais rien.
    @objc private func openUpdates() {
        updater.check()
        settingsWindow.show(tab: .update)
    }

    /// Porte l'état de la mise à jour jusqu'à la barre des menus : pastille
    /// orange sur la loutre et libellé qui nomme la version, plutôt qu'un
    /// résultat qui n'existe que si on pense à ouvrir le bon onglet.
    private func showUpdateAvailability(_ state: Updater.State) {
        if case .available(let release) = state {
            updateMenuItem?.title = "Mettre à jour vers \(release.version)…"
            updateAvailable = true
        } else {
            updateMenuItem?.title = "Rechercher les mises à jour…"
            updateAvailable = false
        }
        refreshStatusTitle()
    }

    private var isLive = false
    private var updateAvailable = false

    /// « ● icône » pendant le Live, « icône • » si une mise à jour attend.
    private func refreshStatusTitle() {
        // Sans image, l'icône est l'emoji : la loutre en couleur.
        let showsEmoji = statusItem?.button?.image == nil
        let title = NSMutableAttributedString()
        if isLive {
            title.append(NSAttributedString(string: "● ", attributes: [.foregroundColor: NSColor.systemRed]))
        }
        if showsEmoji { title.append(NSAttributedString(string: "🦦")) }
        if updateAvailable {
            title.append(NSAttributedString(string: " •", attributes: [.foregroundColor: NSColor.systemOrange]))
        }
        guard let button = statusItem?.button else { return }
        button.attributedTitle = title
        // Le texte ne porte plus que les témoins : celui du Live devant la
        // loutre, celui des mises à jour derrière.
        if showsEmoji {
            button.imagePosition = .noImage
        } else if title.length == 0 {
            button.imagePosition = .imageOnly
        } else {
            button.imagePosition = isLive ? .imageTrailing : .imageLeading
        }
        button.setAccessibilityLabel("OtterIsland")
    }

    /// Les réglages ouvrent notre propre fenêtre (voir `SettingsWindowController`
    /// pour le détail) : `showSettingsWindow:` ne trouvait personne pour lui
    /// répondre dans une app agent, et échouait sans un mot.
    @objc private func openSettings() {
        settingsWindow.show(tab: .general)
    }

    /// Accès fiable au presse-papier depuis le menu, indépendant du raccourci
    /// clavier global (qui peut échouer si la combinaison est déjà prise).
    @objc private func openClipboardWindow() {
        clipboardWindow?.show()
    }

    @objc private func toggleLive() {
        notchController?.viewModel.live.toggle()
    }

    @objc private func customizeLive() {
        notchController?.viewModel.live.openCustomization()
    }

    @objc private func screenParametersChanged() {
        notchController?.showOnActiveScreen()
    }

    func applicationWillTerminate(_ notification: Notification) {
        notchController?.viewModel.usageHistory.save()
        // Rendre la Concentration et la souris dans l'état où on les a trouvées.
        notchController?.viewModel.live.stop(waitForFocus: true)
        NotificationCenter.default.removeObserver(self)
    }
}
