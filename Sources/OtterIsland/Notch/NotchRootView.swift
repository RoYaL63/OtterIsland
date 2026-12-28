import SwiftUI

/// Vue racine hébergée dans le panneau. Ancrée en haut au centre, elle dessine
/// l'encoche noire et bascule collapsed / expanded au survol.
struct NotchRootView: View {
    @ObservedObject var viewModel: NotchViewModel
    @EnvironmentObject var settings: OtterSettings
    @State private var isFileDragTargeted = false
    /// Pointeur posé sur la pastille flottante, avant qu'elle s'ouvre.
    @State private var isPillHovered = false
    /// Palette personnalisée (Réglages › Apparence). Les vues lisent
    /// `Otter.accent` sans l'observer : l'île se reconstruit à chaque
    /// changement de palette pour que tout reprenne la nouvelle couleur.
    @ObservedObject private var appearance = OtterAppearance.shared

    /// Pastilles de la barre d'onglets : des demandes attendent dans l'onglet
    /// IA, ou des décors d'OtterScreen ont une mise à jour. Elles signalent
    /// sans prendre la place du reste de l'île.
    private var tabBadges: Set<NotchTab> {
        var badges: Set<NotchTab> = []
        if !viewModel.inbox.requests.isEmpty { badges.insert(.ai) }
        if viewModel.otterScreenHasUpdates { badges.insert(.otterScreen) }
        return badges
    }

    private var notchWidth: CGFloat { viewModel.metrics?.notchSize.width ?? 200 }
    private var notchHeight: CGFloat { viewModel.metrics?.notchSize.height ?? 32 }

    private var currentWidth: CGFloat { viewModel.isExpanded ? viewModel.expandedSize.width : viewModel.collapsedSize.width }
    private var currentHeight: CGFloat { viewModel.isExpanded ? viewModel.expandedSize.height : viewModel.collapsedSize.height }

    // Île flottante (écran sans encoche). Le verre ne remplit pas tout son
    // emplacement : repliée, la pastille flotte au milieu de la barre des
    // menus ; dépliée, la carte est décollée du bord de l'écran. Rayon et
    // marges sont animés avec le reste, donc la capsule se déroule en carte.
    private var isFloating: Bool { viewModel.isFloating }

    private var glassTopInset: CGFloat {
        guard isFloating else { return 0 }
        return viewModel.isExpanded ? NotchViewModel.floatingTopInset : NotchMetrics.pillMargin
    }

    private var glassBottomInset: CGFloat {
        isFloating && !viewModel.isExpanded ? NotchMetrics.pillMargin : 0
    }

    private var glassRadius: CGFloat {
        if viewModel.isExpanded { return CGFloat(appearance.effectiveCornerRadius) }
        return isFloating ? (notchHeight - 2 * NotchMetrics.pillMargin) / 2 : 10
    }

    var body: some View {
        VStack(spacing: 8) {
            island
            if let hud = viewModel.hud, !viewModel.isExpanded {
                HUDView(state: hud)
                    // Le verre se MATÉRIALISE au lieu d'apparaître : échelle et
                    // glissement partent ensemble, ancrés au bord haut. Un
                    // fondu seul lit comme une image qui s'allume, pas comme
                    // une surface qui arrive.
                    .transition(
                        .move(edge: .top)
                            .combined(with: .opacity)
                            .combined(with: .scale(scale: 0.94, anchor: .top))
                    )
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.2), value: viewModel.hud)
        .id(appearance.revision)
        // Onglet affiché masqué depuis les réglages : on retombe sur le premier visible.
        .onChange(of: settings.visibleTabs) { _, _ in
            if !settings.visibleTabs.contains(viewModel.selectedTab), let first = settings.visibleTabs.first {
                viewModel.selectedTab = first
            }
        }
    }

    private var island: some View {
        ZStack(alignment: .top) {
            NotchGlassBackground(
                topWidth: viewModel.metrics?.hasRealNotch == true ? notchWidth : nil,
                topHeight: notchHeight,
                bottomRadius: glassRadius,
                isExpanded: viewModel.isExpanded,
                isFloating: isFloating
            )
            // L'ombre décolle la carte du bureau : sans elle, un verre clair se
            // confond avec le fond d'écran au lieu de flotter au-dessus.
            .shadow(color: .black.opacity(viewModel.isExpanded ? appearance.effectiveShadow : 0), radius: 18, y: 9)
            .padding(.top, glassTopInset)
            .padding(.bottom, glassBottomInset)
            // La pastille enfle un rien sous le pointeur : elle répond avant
            // de s'ouvrir, au lieu de rester inerte pendant le délai de survol.
            .scaleEffect(isPillHovered && !viewModel.isExpanded ? 1.06 : 1)

            if viewModel.isExpanded {
                // Le contenu émerge du verre : fondu + très légère dilatation
                // depuis le haut, dans le tempo du ressort de l'île.
                expandedContent
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                collapsedContent
            }
        }
        .frame(width: currentWidth, height: currentHeight)
        // La pastille s'élargit et se resserre avec son activité (minuteur,
        // musique), dans le même ressort que l'ouverture de l'île.
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: viewModel.activity)
        // Plein écran sur un écran sans encoche : rien ne doit dépasser sur le film.
        .opacity(viewModel.fullscreenHidden && !viewModel.isExpanded ? 0 : 1)
        .animation(.easeOut(duration: 0.25), value: viewModel.fullscreenHidden)
        .contentShape(Rectangle())
        // Ce onHover ne sert plus qu'à REFERMER. L'ouverture est décidée par
        // `NotchWindowController`, qui exige un pointeur immobile : la laisser
        // aussi ici court-circuitait cette garde dès que la fenêtre acceptait
        // les clics, et l'île s'ouvrait au moindre passage.
        .onHover { hovering in
            guard !hovering else { return }
            viewModel.setExpanded(false)
        }
        // Un fichier glissé au-dessus de l'encoche l'ouvre sur l'Étagère, sinon
        // impossible d'y déposer quoi que ce soit tant qu'elle reste repliée.
        .onDrop(of: [.fileURL], isTargeted: $isFileDragTargeted) { providers in
            viewModel.shelf.handleDrop(providers)
        }
        .onChange(of: isFileDragTargeted) { _, targeted in
            guard targeted else { return }
            viewModel.selectedTab = .shelf
            viewModel.setExpanded(true)
        }
    }

    // Encoche au repos : noire, avec un signal discret si Claude Code attend.
    // Sur un écran sans encoche, c'est une pastille 🦦 qu'on survole ou clique,
    // et qui montre ce qui est en cours (minuteur, musique).
    @ViewBuilder
    private var collapsedContent: some View {
        if isFloating {
            IslandPillContent(
                height: notchHeight,
                activity: viewModel.activity,
                pomodoroText: viewModel.pomodoro.display,
                pomodoroIsRest: viewModel.pomodoro.phase == .rest,
                hasPending: viewModel.inbox.pending != nil
            )
            // Calée sur l'emplacement de la pastille, pas centrée dans la
            // carte : pendant le repli, la loutre attend déjà à sa place au
            // lieu de remonter avec le verre.
            .frame(height: notchHeight)
            .scaleEffect(isPillHovered ? 1.06 : 1)
            .contentShape(Rectangle())
            .onTapGesture { viewModel.setExpanded(true) }
            // Animation portée par le changement d'état, pas par un
            // `.animation(value:)` posé sur le verre : celui-ci aurait aussi
            // capturé le déroulé de la capsule en carte, à contretemps du
            // ressort de l'île.
            .onHover { hovering in
                withAnimation(Otter.hoverMotion) { isPillHovered = hovering }
            }
            .onDisappear { isPillHovered = false }
            .transition(.opacity.animation(.easeOut(duration: 0.16)))
        } else {
            VStack {
                Spacer()
                if viewModel.inbox.pending != nil {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6, height: 6)
                        .padding(.bottom, 2)
                        .transition(.scale)
                }
            }
        }
    }

    private var expandedContent: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                if viewModel.keyboardLocker.isLocked || viewModel.keyboardLocker.permissionDenied {
                    // Le nettoyage passe devant tout : le clavier est bloqué, la
                    // seule sortie doit être visible immédiatement.
                    CleaningCard(permissionDenied: viewModel.keyboardLocker.permissionDenied) {
                        viewModel.unlockCleanup()
                    }
                } else if viewModel.live.isActive, viewModel.liveDetour != nil {
                    HStack {
                        OtterActionLink(title: "Barre Live", icon: "chevron.left", tint: Otter.textSecondary) {
                            viewModel.liveDetour = nil
                        }
                        Spacer(minLength: 0)
                    }
                    panel
                } else if viewModel.live.isActive {
                    LiveToolbar(live: viewModel.live, style: viewModel.live.style)
                } else {
                    HStack(spacing: 8) {
                        // Version compacte : la loutre loge dans la rangée des
                        // onglets, où il reste ~95 pt libres, au lieu de
                        // prendre une colonne de 68 pt à toute la carte.
                        if settings.otterEnabled {
                            OtterSceneView(mood: viewModel.otterMood, event: viewModel.otterEvent)
                                .frame(width: OtterSceneHolder.side, height: OtterSceneHolder.side)
                                .padding(.vertical, -3) // déborde un peu sur l'écart, sans grandir la rangée
                        }
                        liveButton
                        Spacer(minLength: 0)
                        NotchTabBar(
                            selection: $viewModel.selectedTab,
                            maxSlots: tabSlots,
                            badges: tabBadges
                        )
                    }
                    panel
                }
            }
            // Pas de Spacer ici : la colonne de contenu et un Spacer sont tous
            // deux flexibles, le HStack leur partageait donc la largeur et le
            // Spacer en volait une dizaine de points. Résultat, « Batterie » se
            // tronquait alors que la rangée tient largement (143 pt mesurés).
            // Les panneaux sont déjà en maxWidth: .infinity : ils occupent la
            // place, ce qui est exactement ce qu'on veut.
        }
        .padding(.horizontal, 16)
        .padding(.top, viewModel.topChrome)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Cases d'onglets qui tiennent dans la rangée du haut, après la loutre et
    /// le bouton Live. Au-delà, la barre pagine avec une flèche ›, plutôt que
    /// d'écraser le bouton Live (il passait sur deux lignes, « Li / ve »).
    private var tabSlots: Int {
        let content = viewModel.expandedSize.width - 32          // marges de la carte
        let otter: CGFloat = settings.otterEnabled ? OtterSceneHolder.side + 8 : 0
        let live: CGFloat = 54 + 8                                 // bouton Live + écart
        let available = content - otter - live - 8 - NotchTabBar.railPadding
        return max(3, Int(available / NotchTabBar.slotWidth))
    }

    /// Lance le mode présentateur. À gauche de la barre d'onglets, à part :
    /// c'est une action, pas un onglet.
    private var liveButton: some View {
        Button {
            viewModel.live.start()
        } label: {
            HStack(spacing: 4) {
                Circle().fill(Color.red).frame(width: 6, height: 6)
                Text("Live").font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(Otter.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Otter.ink(0.08)))
            // Jamais sur deux lignes, quelle que soit la place laissée.
            .fixedSize()
        }
        .buttonStyle(OtterPressStyle(scale: 0.93))
        .help("Mode présentateur : dessin, effets de curseur, touches, masquage (⌃⌥L)")
    }

    @ViewBuilder
    private var panel: some View {
        switch viewModel.selectedTab {
        case .home:
            OtterStatusPanel(
                battery: viewModel.battery,
                pomodoro: viewModel.pomodoro,
                calendar: viewModel.calendar,
                nowPlaying: viewModel.nowPlaying,
                memory: viewModel.memory,
                showBattery: settings.showBattery,
                onToggleCleanup: { viewModel.toggleCleanup() },
                onOpenMirror: { viewModel.selectedTab = .mirror },
                onOpenAgenda: { viewModel.selectedTab = .agenda },
                onShowAllShortcuts: { viewModel.selectedTab = .shortcuts },
                onAddShortcuts: { viewModel.openSettings(.shortcuts) }
            )
        case .controls:
            ControlsPanel(
                displays: viewModel.displays,
                volume: viewModel.volume,
                keepAwake: viewModel.keepAwake,
                microphone: viewModel.microphone,
                appearance: viewModel.systemAppearance
            )
        case .music:
            MusicPanel(provider: viewModel.nowPlaying, volume: viewModel.volume)
        case .agenda:
            AgendaPanel(calendar: viewModel.calendar, memos: viewModel.memos)
        case .memos:
            MemosPanel(store: viewModel.memos)
        case .shelf:
            ShelfPanel(shelf: viewModel.shelf)
        case .clipboard:
            ClipboardPanel(clipboard: viewModel.clipboard) { item in
                viewModel.pasteFromClipboard(item)
            }
        case .monitor:
            MonitorPanel(
                monitor: viewModel.systemMonitor,
                memory: viewModel.memory,
                battery: viewModel.battery,
                history: viewModel.usageHistory,
                showBattery: settings.showBattery,
                onOpenWindow: { viewModel.openMonitorWindow() }
            )
        case .otterScreen:
            OtterScreenPanel(screen: viewModel.otterScreen)
        case .developer:
            DeveloperPanel(hub: viewModel.devHub)
        case .shortcuts:
            ShortcutsPanel(
                store: QuickShortcutStore.shared,
                onOpenSettings: { viewModel.openSettings(.shortcuts) },
                onToggleMenuBar: { NotificationCenter.default.post(name: .otterToggleMenuBar, object: nil) }
            )
        case .ai:
            AIPanel(monitor: viewModel.aiUsage, inbox: viewModel.inbox, onOpenSettings: { viewModel.openSettings(.ai) })
        case .mirror:
            MirrorPanel { withEffects in viewModel.openMirrorWindow(withEffects: withEffects) }
        case .screenshots:
            ScreenshotsPanel(screenshot: viewModel.screenshot) { url in
                viewModel.copyScreenshot(url)
            }
        }
    }
}
