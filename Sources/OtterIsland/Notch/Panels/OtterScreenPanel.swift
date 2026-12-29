import SwiftUI
import OtterScreenCore
import OtterScreenKit

/// Onglet OtterScreen : les fonds d'écran animés, pilotés depuis l'île.
/// ┌──────────────────────────────────────────────┐
/// │ ≋  Fond animé              [Mettre à jour] ⤨ ◉ │  état, mises à jour (ou « Gérer ici »\n/// │                                                  │  si l'app OtterScreen l'affiche), marche/arrêt
/// │    Jour · 24 images/s                            │
/// └──────────────────────────────────────────────┘
///  ┌──────┐ ┌──────┐ ┌──────┐ ┌──────┐
///  │      │ │     ●│ │  ↓   │ │  ↓   │   ● = mise à jour disponible
///  └──────┘ └──────┘ └──────┘ └──────┘   ↓ = pas encore téléchargé
///  Rivière   Refuge   Biblio…   Toits
///  [ Animé | Fixe ] [ Auto | Jour | Nuit ] [ Entier | Rempli ] [ ☀ Soleil ]
struct OtterScreenPanel: View {
    @ObservedObject var screen: OtterScreenController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OtterTile { header }
            if screen.decors.isEmpty {
                OtterEmptyState(
                    icon: "water.waves",
                    title: screen.isChecking ? "Recherche des décors…" : "Aucun décor pour l'instant",
                    subtitle: screen.isChecking ? nil : (screen.problem ?? "Les décors se téléchargent depuis le dépôt OtterScreen.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                gallery
                Spacer(minLength: 0)
                controls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { screen.panelAppeared() }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 8) {
            OtterIconBadge(icon: "water.waves", tint: screen.isOn ? Otter.accent : Otter.textPrimary, size: 21, isFilled: screen.isOn)
            VStack(alignment: .leading, spacing: 1) {
                Text("Fond animé")
                    .font(.otterTitle)
                    .foregroundStyle(Otter.textPrimary)
                Text(statusLine)
                    .font(.otterMeta)
                    .foregroundStyle(hasWarning ? Otter.warning : Otter.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let other = screen.otherHostName {
                // Un seul moteur affiche le fond : ce bouton le prend ici, et
                // l'autre app se retire.
                OtterActionLink(title: "Gérer ici", icon: "arrow.down.left.circle", tint: Otter.accent) { screen.setOn(true) }
                    .disabled(!screen.isReady)
                    .opacity(screen.isReady ? 1 : 0.45)
                    .help(screen.isReady
                        ? "Affiche le fond animé depuis l'île : l'app \(other) se ferme, son icône quitte la barre des menus et elle ne s'ouvrira plus à la connexion."
                        : "Choisis d'abord un décor : il se télécharge, puis ce bouton fait passer le fond animé dans l'île.")
            } else if screen.updateCount > 0 {
                OtterActionLink(
                    title: screen.updateCount == 1 ? "Mettre à jour" : "Mettre à jour (\(screen.updateCount))",
                    icon: "arrow.down.circle", tint: Otter.accent
                ) { screen.updateAll() }
                    .help("Télécharge la nouvelle version des décors marqués d'un point.")
            }
            // Tant qu'une autre app affiche le fond, ce n'est pas l'île qui tire.
            if screen.isReady, screen.isOn || screen.otherHostName == nil { shuffleMenu }
            Toggle("Fond animé", isOn: Binding(get: { screen.isOn }, set: { screen.setOn($0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .tint(Otter.accent)
                .disabled(!screen.isReady)
                .help(screen.isReady ? "Affiche ou retire le fond animé. Éteint, le fond d'écran de macOS revient." : "Choisis d'abord un décor.")
        }
    }

    /// ⤨ : un autre décor au hasard, chaque jour ou à chaque déverrouillage.
    private var shuffleMenu: some View {
        let active = screen.shuffle != .off
        return Menu {
            Picker("Changer de décor", selection: Binding(get: { screen.shuffle }, set: { screen.setShuffle($0) })) {
                ForEach(OtterScreenController.Shuffle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Changer maintenant") { screen.shuffleNow() }
                .disabled(!screen.canShuffle)
        } label: {
            // Couleur posée sur l'image même : le libellé d'un Menu macOS
            // ignore celle héritée.
            Image(systemName: "shuffle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(active ? Otter.onAccent : Otter.textSecondary)
                .frame(width: 28, height: 22)
                .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .background {
            if active {
                Capsule().fill(Otter.accentGradient)
            } else {
                Capsule().fill(Otter.tileFill)
            }
        }
        .overlay(SpecularRim(shape: Capsule(), strength: 0.45, lineWidth: 0.75).allowsHitTesting(false))
        .animation(Otter.selectionMotion, value: active)
        .help(screen.canShuffle
            ? "Décor au hasard, parmi ceux téléchargés : \(screen.shuffle.title.lowercased()). « À chaque déverrouillage » vaut aussi quand l'écran se rallume et au lancement d'OtterIsland."
            : "Décor au hasard : télécharge au moins deux décors pour qu'il y ait de quoi changer.")
    }

    /// Deux moteurs à la fois : seulement avec une ancienne app OtterScreen.
    private var overlapsOther: Bool { screen.isOn && screen.otherHostName != nil }
    private var hasWarning: Bool { screen.problem != nil || overlapsOther }

    private var statusLine: String {
        if let problem = screen.problem { return problem }
        if let other = screen.otherHostName {
            return screen.isOn ? "L'app \(other) tourne aussi : deux fonds" : "Géré par l'app \(other)"
        }
        if !screen.isReady { return "Choisis un décor : il se télécharge une fois." }
        guard screen.isOn else { return "Éteint" }
        var line = screen.status.title
        if screen.phase == .automatic, !screen.status.sunDetail.isEmpty { line += " · " + screen.status.sunDetail }
        return line
    }

    // MARK: Décors

    private var gallery: some View {
        // Quatre décors tiennent côte à côte ; au-delà, la rangée défile.
        Group {
            if screen.decors.count > 4 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(screen.decors) { tile($0).frame(width: 90) }
                    }
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(screen.decors) { tile($0) }
                }
            }
        }
    }

    private func tile(_ decor: OtterScreenController.Decor) -> some View {
        DecorTile(
            decor: decor,
            thumbnail: screen.thumbnails[decor.id],
            isSelected: screen.selectedID == decor.id,
            isOn: screen.isOn
        ) { screen.choose(decor) }
            .contextMenu {
                switch decor.availability {
                case .notInstalled:
                    Button("Télécharger (\(DecorTile.size(decor.scene.bytes)))") { screen.choose(decor) }
                case .updateAvailable:
                    Button("Mettre à jour (\(DecorTile.size(decor.scene.bytes)))") { screen.update(decor) }
                    Button("Supprimer du Mac") { screen.remove(decor) }
                case .upToDate:
                    Button("Supprimer du Mac") { screen.remove(decor) }
                }
            }
    }

    // MARK: Réglages

    private var controls: some View {
        HStack(spacing: 6) {
            OtterSegments(
                options: [(true, "Animé"), (false, "Fixe")],
                selection: screen.isAnimated,
                help: "Animé : la vidéo du décor, en pause dès que le bureau est caché. Fixe : une image, sans rien consommer."
            ) { screen.setAnimated($0) }
            OtterSegments(
                options: [(OtterScreenController.Phase.automatic, "Auto"), (.day, "Jour"), (.night, "Nuit")],
                selection: screen.phase,
                help: "Auto : le décor passe du jour à la nuit avec l'heure."
            ) { screen.setPhase($0) }
            OtterSegments(
                options: [(false, "Entier"), (true, "Rempli")],
                selection: screen.fillsScreen,
                help: "Entier : tout le décor reste visible, avec des marges à ses couleurs sur un écran moins large que lui. Rempli : le décor couvre tout l'écran, quitte à rogner ses côtés."
            ) { screen.setFillsScreen($0) }
            sunChip
        }
        .opacity(screen.isReady ? 1 : 0.4)
        .allowsHitTesting(screen.isReady)
    }

    private var sunChip: some View {
        let active = screen.followsSun && screen.phase == .automatic
        return Button { screen.toggleSun() } label: {
            HStack(spacing: 4) {
                Image(systemName: screen.followsSun ? "sun.max.fill" : "sun.max")
                    .font(.system(size: 10, weight: .semibold))
                Text("Soleil")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(active ? Otter.onAccent : Otter.textSecondary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background {
                if active {
                    Capsule().fill(Otter.accentGradient)
                } else {
                    Capsule().fill(Otter.tileFill)
                }
            }
            .overlay(SpecularRim(shape: Capsule(), strength: 0.45, lineWidth: 0.75))
            .contentShape(Capsule())
        }
        .buttonStyle(OtterPressStyle(scale: 0.95))
        .opacity(screen.phase == .automatic ? 1 : 0.45)
        .disabled(screen.phase != .automatic)
        .animation(Otter.selectionMotion, value: active)
        .help(screen.followsSun
            ? "Le jour et la nuit suivent le lever et le coucher du soleil, d'après la position approximative du Mac. Clic : revenir aux horaires fixes."
            : "Faire suivre le lever et le coucher du soleil plutôt que des horaires fixes (Réglages › Fonctionnalités). macOS demandera l'accès à la position.")
    }
}

// MARK: - Vignette d'un décor

private struct DecorTile: View {
    let decor: OtterScreenController.Decor
    let thumbnail: NSImage?
    let isSelected: Bool
    let isOn: Bool
    let action: () -> Void

    @State private var isHovering = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Otter.Radius.small, style: .continuous) }

    static func size(_ bytes: Int) -> String { "\(Int((Double(bytes) / 1_000_000).rounded())) Mo" }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                picture
                Text(decor.scene.title)
                    .font(.otterMeta)
                    .foregroundStyle(isSelected ? Otter.textPrimary : Otter.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(OtterPressStyle(scale: 0.96))
        .onHover { isHovering = $0 }
        .animation(Otter.hoverMotion, value: isHovering)
        .animation(Otter.selectionMotion, value: isSelected)
        .help(help)
    }

    private var help: String {
        if decor.progress != nil { return "Téléchargement en cours…" }
        switch decor.availability {
        case .notInstalled: return "Télécharger « \(decor.scene.title) » (\(Self.size(decor.scene.bytes))) et l'afficher."
        case .updateAvailable: return "Une nouvelle version de ce décor est disponible. Clic droit : mettre à jour."
        case .upToDate: return "Afficher « \(decor.scene.title) ». Clic droit : supprimer du Mac."
        }
    }

    private var picture: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Otter.tileFill
                }
            }
            .overlay {
                // Voile sur ce qui n'est pas (encore) sur le Mac.
                if !decor.isInstalled || decor.progress != nil {
                    Color.black.opacity(isHovering ? 0.3 : 0.45)
                }
            }
            .overlay {
                if decor.progress == nil, !decor.isInstalled {
                    // Le poids se lit avant de cliquer : c'est un téléchargement.
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                        Text(Self.size(decor.scene.bytes))
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress = decor.progress {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(Otter.accent)
                            .frame(width: max(4, proxy.size.width * progress))
                            .animation(.linear(duration: 0.2), value: progress)
                    }
                    .frame(height: 3)
                    .background(Capsule().fill(.white.opacity(0.25)))
                    .padding(5)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isSelected ? (isOn ? Otter.accent : Otter.ink(0.55)) : Otter.ink(isHovering ? 0.28 : 0.12),
                    lineWidth: isSelected ? 1.5 : 0.75
                )
            }
            .overlay(alignment: .topTrailing) {
                // Le marqueur : ce décor a une version plus récente.
                if decor.availability == .updateAvailable, decor.progress == nil {
                    Circle().fill(Otter.warning).frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.5))
                        .padding(4)
                }
            }
    }
}

// MARK: - Sélecteur à segments

/// Petit sélecteur du Centre de contrôle : une capsule, la valeur choisie en
/// pastille pleine.
private struct OtterSegments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let selection: Value
    let help: String
    let onSelect: (Value) -> Void

    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                Button {
                    withAnimation(Otter.selectionMotion) { onSelect(option.value) }
                } label: {
                    Text(option.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(selection == option.value ? Otter.onAccent : Otter.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background {
                            if selection == option.value {
                                Capsule().fill(Otter.accentGradient)
                                    .matchedGeometryEffect(id: "selection", in: indicator)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(OtterPressStyle(scale: 0.95))
            }
        }
        .padding(2)
        .background(Capsule().fill(Otter.tileFill))
        .overlay(SpecularRim(shape: Capsule(), strength: 0.45, lineWidth: 0.75))
        .help(help)
    }
}
