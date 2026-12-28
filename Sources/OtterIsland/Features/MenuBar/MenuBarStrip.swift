import AppKit
import Combine
import SwiftUI

/// État de la rangée d'icônes déroulée sous la barre des menus.
@MainActor
final class MenuBarStripModel: ObservableObject {
    enum Phase {
        case loading, needsPermission, ready
    }

    @Published var phase: Phase = .loading
    @Published var items: [MenuBarExtra] = []
    @Published var icons: [pid_t: NSImage] = [:]
    /// Toutes les icônes, et pas seulement celles que macOS a cachées.
    @Published var showsAll = false
    @Published var hoveredName: String?
    /// Nombre d'icônes qui tiennent sur la ligne, d'après la largeur de l'écran.
    @Published var capacity = 30

    var isHovering = false
    var onPress: (MenuBarExtra) -> Void = { _ in }
    var onRequestPermission: () -> Void = {}

    var listed: [MenuBarExtra] { showsAll ? items : items.filter(\.isHidden) }
    var shown: [MenuBarExtra] { Array(listed.prefix(capacity)) }
    var overflow: Int { max(0, listed.count - capacity) }
}

/// La rangée : une capsule du même verre que l'île, une seule ligne.
struct MenuBarStripView: View {
    @ObservedObject var model: MenuBarStripModel

    static let height: CGFloat = 34
    static let cell: CGFloat = 28
    static let captionWidth: CGFloat = 118

    var body: some View {
        HStack(spacing: 2) {
            switch model.phase {
            case .loading:
                ProgressView().controlSize(.small).padding(.trailing, 6)
                caption("Lecture de la barre…")
            case .needsPermission:
                Image(systemName: "lock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Otter.textSecondary)
                    .padding(.trailing, 4)
                Text("Accessibilité requise pour lister les icônes")
                    .font(.otterLabel)
                    .foregroundStyle(Otter.textPrimary)
                    .padding(.trailing, 8)
                Button(action: model.onRequestPermission) {
                    Text("Autoriser")
                        .font(.otterLabel.weight(.semibold))
                        .foregroundStyle(Otter.onAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Otter.accent))
                }
                .buttonStyle(OtterPressStyle())
            case .ready:
                caption(model.hoveredName ?? title)
                ForEach(model.shown) { item in
                    StripCell(item: item, icon: model.icons[item.pid]) {
                        model.onPress(item)
                    } onHover: { hovering in
                        if hovering {
                            model.hoveredName = item.name
                        } else if model.hoveredName == item.name {
                            model.hoveredName = nil
                        }
                    }
                }
                if model.overflow > 0 {
                    Text("+\(model.overflow)")
                        .font(.otterMeta)
                        .foregroundStyle(Otter.textTertiary)
                        .padding(.horizontal, 4)
                }
                scopeButton
            }
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(
            NotchGlassBackground(topWidth: nil, topHeight: Self.height, bottomRadius: Self.height / 2,
                                 isExpanded: false, isFloating: true)
        )
        .onHover { model.isHovering = $0 }
        .fixedSize()
    }

    private var title: String {
        if model.listed.isEmpty { return model.showsAll ? "Aucune icône" : "Rien de caché" }
        return model.showsAll ? "Toutes les icônes" : "Icônes cachées"
    }

    /// Largeur fixe : survoler une icône change le texte sans faire bouger la ligne.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.otterLabel)
            .foregroundStyle(model.hoveredName == nil ? Otter.textSecondary : Otter.textPrimary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: Self.captionWidth, alignment: .leading)
    }

    private var scopeButton: some View {
        Button {
            model.showsAll.toggle()
        } label: {
            Image(systemName: model.showsAll ? "eye.slash" : "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Otter.textSecondary)
                .frame(width: Self.cell, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(OtterPressStyle(scale: 0.9))
        .onHover { hovering in
            model.hoveredName = hovering ? (model.showsAll ? "Cachées seulement" : "Toutes les icônes") : nil
        }
        .accessibilityLabel(model.showsAll ? "Afficher seulement les icônes cachées" : "Afficher toutes les icônes")
    }
}

/// Une icône de la rangée : l'icône de son app, ou un symbole pour celles du système.
private struct StripCell: View {
    let item: MenuBarExtra
    let icon: NSImage?
    let onPress: () -> Void
    let onHover: (Bool) -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onPress) {
            glyph
                .frame(width: MenuBarStripView.cell, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: Otter.Radius.small, style: .continuous)
                        .fill(isHovering ? Otter.tileFillActive : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(OtterPressStyle(scale: 0.9))
        .onHover { hovering in
            withAnimation(Otter.hoverMotion) { isHovering = hovering }
            onHover(hovering)
        }
        .accessibilityLabel(item.name)
    }

    @ViewBuilder
    private var glyph: some View {
        if let symbol = item.systemSymbol {
            // Un nom de symbole absent de cette version de macOS ne dessine
            // rien : on retombe sur le symbole générique.
            let known = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil
            Image(systemName: known ? symbol : "menubar.rectangle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Otter.textPrimary)
        } else if let icon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Otter.textSecondary)
        }
    }
}

/// Le panneau qui porte la rangée, juste sous la barre des menus. Il ne prend
/// jamais le clavier ni le premier plan : l'app qu'on utilisait garde ses menus.
@MainActor
final class MenuBarStripController {
    let model = MenuBarStripModel()
    var onClose: () -> Void = {}

    private var panel: NSPanel?
    private var hosting: NSHostingView<MenuBarStripView>?
    private var clickMonitor: Any?
    private var closeTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    /// Bord droit visé (celui du point) et écran, gardés pour replacer le
    /// panneau quand son contenu change de largeur.
    private var anchorMaxX: CGFloat?
    private var screenFrame: CGRect = .zero
    private var barBottom: CGFloat = 0

    private static let gap: CGFloat = 5
    private static let edgeMargin: CGFloat = 8

    var isVisible: Bool { panel?.isVisible ?? false }

    init() {
        // Le contenu change (lecture finie, « tout afficher ») : la capsule
        // change de largeur, le panneau suit.
        Publishers.CombineLatest4(model.$phase, model.$items, model.$showsAll, model.$capacity)
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layout(animated: false) }
            .store(in: &cancellables)
    }

    func show(anchorMaxX: CGFloat?, on screen: NSScreen, autoCloseAfter delay: TimeInterval) {
        self.anchorMaxX = anchorMaxX
        screenFrame = screen.frame
        // Barre des menus masquée automatiquement : `visibleFrame` monte
        // jusqu'en haut, on garde alors la place d'une barre.
        barBottom = min(screen.visibleFrame.maxY, screen.frame.maxY - 24)
        let fixed = MenuBarStripView.captionWidth + MenuBarStripView.cell + 60
        model.capacity = max(4, Int((screen.frame.width - 2 * Self.edgeMargin - fixed) / (MenuBarStripView.cell + 2)))
        model.hoveredName = nil

        let panel = self.panel ?? makePanel()
        self.panel = panel
        layout(animated: false)

        // Fondu seul : le cadre, lui, doit rester libre de suivre le contenu
        // (la lecture se termine souvent pendant l'apparition).
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        // Un clic ailleurs referme, comme un menu.
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
        scheduleClose(after: delay)
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        closeTimer?.invalidate()
        closeTimer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel.orderOut(nil)
        model.isHovering = false
        onClose()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: MenuBarStripView(model: model))
        panel.contentView = hosting
        self.hosting = hosting
        return panel
    }

    /// Cale le panneau sur la taille de la capsule : bord droit sous le point,
    /// sans jamais sortir de l'écran.
    private func layout(animated: Bool) {
        guard let panel, let hosting else { return }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let rightLimit = screenFrame.maxX - Self.edgeMargin
        let right = min((anchorMaxX ?? rightLimit) + 6, rightLimit)
        let x = max(screenFrame.minX + Self.edgeMargin, right - size.width)
        let frame = CGRect(x: x, y: barBottom - Self.gap - size.height, width: size.width, height: size.height)
        panel.setFrame(frame, display: true, animate: animated)
    }

    /// Referme toute seule après `delay` secondes, sauf tant que le pointeur
    /// est dessus. Zéro : ne se referme qu'au clic.
    private func scheduleClose(after delay: TimeInterval) {
        closeTimer?.invalidate()
        guard delay > 0 else { return }
        closeTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.model.isHovering {
                    self.scheduleClose(after: 3)
                } else {
                    self.close()
                }
            }
        }
    }
}
