import SwiftUI

/// Onglet Contrôles : un petit Centre de contrôle dans l'île.
/// ┌───────────────────────────────────────────┐
/// │ 🖥  MPG 341QR      ━━━━━━━━●━━━━   70 %   │  un curseur par écran,
/// │ 💻  Écran intégré  ━━━━●━━━━━━━━   56 %   │  externes compris
/// │ 🔊  Volume         ━━━━━━●━━━━━━   45 %   │
/// └───────────────────────────────────────────┘
/// [ Anti-veille ] [ Micro ] [ Apparence ] [ Écrans ]
/// (sur deux rangées tant qu'il y a la place : jusqu'à deux écrans)
///
/// La raison d'être de l'onglet est la première ligne : macOS ne propose
/// aucun réglage de luminosité pour un moniteur externe, il faut aller
/// chercher les boutons derrière l'écran.
struct ControlsPanel: View {
    @ObservedObject var displays: DisplayBrightnessController
    @ObservedObject var volume: VolumeMonitor
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var microphone: MicrophoneMute
    @ObservedObject var appearance: SystemAppearance

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OtterTile {
                // Au-delà de trois écrans, la liste défile plutôt que de
                // pousser les boutons hors de la carte.
                if displays.displays.count > 3 {
                    ScrollView(.vertical, showsIndicators: false) { sliders }
                } else {
                    sliders
                }
            }
            Spacer(minLength: 0)
            // Deux rangées de deux tant que la hauteur le permet : les boutons
            // sont larges, leurs libellés entiers. À partir de trois écrans,
            // les curseurs ont besoin de la place et tout passe sur une ligne.
            if isCompact {
                HStack(spacing: 6) {
                    keepAwakeChip
                    microphoneChip
                    appearanceChip
                    displaysOffChip
                }
            } else {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        keepAwakeChip
                        microphoneChip
                    }
                    HStack(spacing: 6) {
                        appearanceChip
                        displaysOffChip
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            displays.startWatching()
            microphone.refresh()
        }
        .onDisappear { displays.stopWatching() }
    }

    private var isCompact: Bool { displays.displays.count >= 3 }

    // MARK: Curseurs

    private var sliders: some View {
        VStack(spacing: 8) {
            ForEach(displays.displays) { display in
                displayRow(display)
            }
            volumeRow
        }
    }

    private func displayRow(_ display: DisplayLevel) -> some View {
        ControlSliderRow(
            icon: display.isBuiltIn ? "laptopcomputer" : "display",
            label: display.name,
            value: Binding(
                get: { display.brightness },
                set: { displays.setBrightness($0, for: display.id) }
            ),
            isEnabled: display.method != .pending,
            help: help(for: display)
        )
    }

    private func help(for display: DisplayLevel) -> String {
        switch display.method {
        case .pending:
            return "Interrogation de l'écran…"
        case .native:
            return "Luminosité de \(display.name)"
        case .ddc:
            return "Luminosité de \(display.name) : le rétroéclairage du moniteur, réglé par le câble (DDC)"
        case .software:
            return "\(display.name) ne répond pas aux commandes de luminosité : seule l'image est assombrie, le rétroéclairage ne baisse pas"
        }
    }

    private var volumeRow: some View {
        ControlSliderRow(
            icon: volumeIcon,
            label: "Volume",
            value: Binding(
                get: { Double(volume.volume) },
                set: { volume.setVolume(Float($0)) }
            ),
            isEnabled: true,
            help: "Volume du Mac",
            iconAction: volume.canMute ? { volume.toggleMute() } : nil,
            iconTint: volume.isMuted ? Otter.warning : Otter.textPrimary
        )
    }

    private var volumeIcon: String {
        if volume.isMuted || volume.volume == 0 { return "speaker.slash.fill" }
        if volume.volume < 0.34 { return "speaker.wave.1.fill" }
        if volume.volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    // MARK: Boutons

    private var keepAwakeChip: some View {
        // Le temps restant se relit toutes les 20 s : pas de minuterie à la
        // seconde pour un affichage à la minute.
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            ControlChip(
                icon: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                title: "Anti-veille",
                status: keepAwake.isActive ? (keepAwake.remainingText ?? "Active") : "Inactive",
                isOn: keepAwake.isActive,
                help: "Empêche l'écran de s'éteindre et le Mac de s'endormir. Clic droit : choisir une durée."
            ) { keepAwake.toggle() }
        }
        .contextMenu {
            ForEach(KeepAwake.presets, id: \.self) { minutes in
                Button(minutes < 60 ? "Pendant \(minutes) min" : "Pendant \(minutes / 60) h") {
                    keepAwake.start(minutes: minutes)
                }
            }
            Button("Jusqu'à ce que je l'arrête") { keepAwake.start(minutes: nil) }
            if keepAwake.isActive {
                Divider()
                Button("Arrêter") { keepAwake.stop() }
            }
        }
    }

    private var microphoneChip: some View {
        ControlChip(
            icon: microphone.isMuted ? "mic.slash.fill" : "mic.fill",
            title: "Micro",
            status: !microphone.isAvailable ? "Indisponible" : (microphone.isMuted ? "Coupé" : "Ouvert"),
            isOn: microphone.isMuted,
            onTint: Otter.warning,
            help: microphone.isAvailable
                ? "Coupe le micro du Mac pour toutes les apps (Meet, Teams, Zoom…)"
                : "Aucun micro réglable n'est branché"
        ) { microphone.toggle() }
        .disabled(!microphone.isAvailable)
    }

    private var appearanceChip: some View {
        ControlChip(
            icon: appearance.isDark ? "moon.fill" : "sun.max.fill",
            title: "Apparence",
            status: appearance.isDark ? "Sombre" : "Claire",
            isOn: appearance.isDark,
            help: "Bascule macOS entre le mode clair et le mode sombre"
        ) { appearance.toggle() }
    }

    private var displaysOffChip: some View {
        ControlChip(
            icon: "moon.zzz.fill",
            title: "Écrans",
            status: "Éteindre",
            isOn: false,
            help: "Éteint tous les écrans tout de suite ; une touche ou la souris les rallume"
        ) { SystemAppearance.sleepDisplays() }
    }
}

// MARK: - Rangée curseur

/// Icône, nom, curseur, pourcentage. Même colonne d'icônes que les rangées
/// d'indicateurs de l'accueil (`OtterStatRow`).
private struct ControlSliderRow: View {
    let icon: String
    let label: String
    @Binding var value: Double
    let isEnabled: Bool
    let help: String
    /// Rend l'icône cliquable (couper le son).
    var iconAction: (() -> Void)?
    var iconTint: Color = Otter.textPrimary

    var body: some View {
        HStack(spacing: 8) {
            if let iconAction {
                Button(action: iconAction) { OtterIconBadge(icon: icon, tint: iconTint) }
                    .buttonStyle(OtterPressStyle(scale: 0.9))
            } else {
                OtterIconBadge(icon: icon, tint: iconTint)
            }
            Text(label)
                .font(.otterLabel)
                .tracking(Otter.trackingSmall)
                .foregroundStyle(Otter.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 104, alignment: .leading)
            OtterSlider(value: $value)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.4)
            Text(isEnabled ? "\(Int((value * 100).rounded())) %" : "…")
                .font(.otterValue)
                .foregroundStyle(Otter.textPrimary)
                .frame(width: 38, alignment: .trailing)
        }
        .help(help)
    }
}

/// Curseur capsule façon Centre de contrôle : toute la piste se saisit, pas
/// seulement un bouton de 12 pt. Le niveau se lit sur le remplissage.
///
/// Écrit à la main plutôt qu'avec `Slider` : en taille mini, le curseur
/// système est une ligne d'un point avec un pouce minuscule, et sa teinte ne
/// suit pas le verre de l'île.
struct OtterSlider: View {
    @Binding var value: Double
    var tint: Color = Otter.accent

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    @State private var isDragging = false

    private static let knob: CGFloat = 13
    private var trackHeight: CGFloat { isHovering || isDragging ? 7 : 5 }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let level = min(1, max(0, value))
            // La poignée reste entièrement dans la piste aux deux bouts.
            let knobX = (width - Self.knob) * level
            ZStack(alignment: .leading) {
                Capsule().fill(Otter.ink(0.14))
                    .frame(height: trackHeight)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.95), tint.opacity(0.68)],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: knobX + Self.knob / 2, height: trackHeight)
                // Sans poignée, la piste se lisait comme une jauge : on ne
                // devinait pas qu'elle se saisit.
                Circle()
                    .fill(Color.white)
                    .frame(width: Self.knob, height: Self.knob)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .scaleEffect(isDragging ? 1.12 : 1)
                    .offset(x: knobX)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled, width > Self.knob else { return }
                        isDragging = true
                        // Le pointeur tient le CENTRE de la poignée.
                        value = min(1, max(0, (gesture.location.x - Self.knob / 2) / (width - Self.knob)))
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        // 18 pt de haut pour la cible, bien plus que la piste dessinée.
        .frame(height: 18)
        .onHover { isHovering = $0 && isEnabled }
        .animation(Otter.hoverMotion, value: trackHeight)
        .animation(Otter.pressMotion, value: isDragging)
    }
}

// MARK: - Bouton à état

/// Module à bascule du Centre de contrôle : pastille pleine quand c'est actif,
/// un titre, et l'état écrit en clair dessous (« Coupé », « 42 min »).
private struct ControlChip: View {
    let icon: String
    let title: String
    let status: String
    let isOn: Bool
    var onTint: Color = Otter.accent
    let help: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                OtterIconBadge(
                    icon: icon,
                    tint: isOn ? onTint : Otter.textPrimary,
                    size: 21,
                    isFilled: isOn
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Otter.textPrimary)
                        .lineLimit(1)
                        // Sur une seule ligne de quatre boutons, « Anti-veille »
                        // se resserre d'un demi-point plutôt que de se tronquer.
                        .minimumScaleFactor(0.8)
                    Text(status)
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(isOn ? onTint : Otter.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .glassTile(
                in: RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous),
                fill: isHovering ? Otter.tileFillActive : Otter.tileFill
            )
            .contentShape(RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous))
        }
        .buttonStyle(OtterPressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
        .animation(Otter.hoverMotion, value: isHovering)
        .animation(Otter.selectionMotion, value: isOn)
        .help(help)
    }
}
