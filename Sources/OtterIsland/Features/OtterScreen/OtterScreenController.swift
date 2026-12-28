import AppKit
import Combine
import OtterScreenCore
import OtterScreenKit

/// OtterScreen dans l'île : les fonds d'écran animés, sans icône de barre des
/// menus. Le moteur vient du paquet OtterScreen (le même que l'app autonome) ;
/// les décors, eux, ne sont pas dans l'app : on les télécharge à la demande
/// depuis le dépôt OtterScreen, dans un dossier commun.
///
///     catalogue du dépôt ──▶ décors proposés ──▶ téléchargés ──▶ moteur
///            │                                        │
///            └── révision différente de celle installée = mise à jour à
///                signaler (pastille de l'onglet, point sur le décor)
///
/// Rien ne part sur le réseau tant qu'on n'a ni ouvert l'onglet ni installé
/// de décor.
///
/// Un seul moteur affiche le fond : si l'app OtterScreen le gère déjà, l'île
/// ne démarre pas le sien de son propre chef. C'est « Gérer ici » qui tranche,
/// et l'app cède alors (et inversement, si on choisit l'app).
@MainActor
final class OtterScreenController: ObservableObject {
    static let shared = OtterScreenController()

    struct Decor: Identifiable, Equatable {
        let scene: PublishedScene
        var availability: SceneAvailability
        /// Téléchargement en cours, de 0 à 1.
        var progress: Double?

        var id: String { scene.id }
        var isInstalled: Bool { availability != .notInstalled }
    }

    /// Jour, nuit, ou selon l'heure : la moitié « quand » du mode d'affichage.
    enum Phase: Hashable { case automatic, day, night }

    @Published private(set) var decors: [Decor] = []
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    @Published private(set) var isOn = false
    @Published private(set) var selectedID: String?
    @Published private(set) var mode = DisplayMode.adaptive
    @Published private(set) var status = ScreenEngine.Status()
    @Published private(set) var followsSun = false
    @Published private(set) var dawn = 7.0
    @Published private(set) var dusk = 19.0
    /// Dernier souci à montrer (réseau, téléchargement abîmé).
    @Published private(set) var problem: String?
    @Published private(set) var isChecking = false
    /// Nom de l'autre app qui gère le fond animé (l'app OtterScreen), s'il y
    /// en a une. Île éteinte : c'est elle qui affiche. Île allumée : une
    /// ancienne version de l'app, qui ne sait pas céder, dessine par-dessus.
    @Published private(set) var otherHostName: String?

    var updateCount: Int { decors.filter { $0.availability == .updateAvailable }.count }
    var hasInstalledDecor: Bool { decors.contains(where: \.isInstalled) }
    /// Vrai dès qu'un décor installé peut être affiché.
    var isReady: Bool { engine != nil || isPreview }

    private let library = SceneLibrary()
    private let defaults = UserDefaults.standard
    private var catalog: PublishedCatalog?
    private var engine: ScreenEngine?
    private var downloading: Set<String> = []
    private var lastCheck: Date?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private enum Keys {
        static let isOn = "otterScreenOn"
        /// Préfixe des réglages du moteur (décor, mode, soleil, horaires).
        static let engine = "otterScreen"
    }

    /// Identifiants de l'app autonome, sous son nom actuel et l'ancien.
    private static let standaloneIdentifiers = ["com.otterwise.otterscreen", "local.otterwise.live"]

    /// Aperçu de design : un état figé, sans moteur ni réseau.
    private let isPreview: Bool

    private init() { isPreview = false }

    /// Pour les aperçus de design et les images du site.
    init(previewDecors: [Decor], thumbnails: [String: NSImage], selectedID: String?, isOn: Bool, status: ScreenEngine.Status) {
        isPreview = true
        decors = previewDecors
        self.thumbnails = thumbnails
        self.selectedID = selectedID
        self.isOn = isOn
        self.status = status
    }

    // MARK: Cycle de vie

    /// Au lancement d'OtterIsland : remet le fond d'écran s'il était allumé.
    func start() {
        guard timer == nil, !isPreview else { return }
        catalog = library.cachedCatalog()
        rebuild()
        loadThumbnails()

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookForOtherHost() }
            })
        }
        // Un moteur démarre ou s'arrête dans une autre app.
        observers.append(DistributedNotificationCenter.default().addObserver(forName: EngineHost.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookForOtherHost() }
        })
        lookForOtherHost()

        // Les mises à jour de décors : au lancement, puis quatre fois par jour,
        // seulement pour qui s'en sert.
        let timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfUsed() }
        }
        timer.tolerance = 600
        self.timer = timer
        checkIfUsed()
    }

    private func checkIfUsed() {
        if isOn || hasInstalledDecor { check() }
    }

    /// L'onglet vient de s'afficher.
    func panelAppeared() {
        guard !isPreview else { return }
        lookForOtherHost()
        check()
    }

    // MARK: Catalogue

    /// Relit le catalogue du dépôt, au plus une fois toutes les dix minutes
    /// sauf demande explicite.
    func check(force: Bool = false) {
        guard !isChecking else { return }
        if !force, let lastCheck, Date().timeIntervalSince(lastCheck) < 600 { return }
        isChecking = true
        Task {
            do {
                catalog = try await library.refresh()
                problem = nil
            } catch {
                // Sans réseau, on garde le dernier catalogue lu, sans rien dire.
                if catalog == nil { problem = "Décors indisponibles pour l'instant. Vérifie ta connexion." }
            }
            lastCheck = Date()
            isChecking = false
            rebuild()
            loadThumbnails()
        }
    }

    /// Recalcule l'état de chaque décor et tient le moteur au courant de ce
    /// qui est installé.
    private func rebuild() {
        let scenes = catalog?.scenes ?? []
        decors = scenes.map { scene in
            Decor(scene: scene, availability: library.availability(of: scene),
                  progress: downloading.contains(scene.id) ? (decors.first { $0.id == scene.id }?.progress ?? 0) : nil)
        }
        let installed = catalog.map(library.installedScenes(in:)) ?? []
        if installed.isEmpty {
            engine?.stop()
            engine = nil
            if isOn { isOn = false }
            selectedID = nil
            return
        }
        if let engine {
            engine.setScenes(installed)
        } else {
            let engine = ScreenEngine(scenes: installed, store: library.store, defaults: defaults,
                                      keyPrefix: Keys.engine, followsSunByDefault: false)
            engine.onChange = { [weak self] in self?.reflect() }
            engine.onDisplaced = { [weak self] _ in self?.displaced() }
            self.engine = engine
        }
        reflect()
        resumeIfFree()
    }

    /// Le fond était allumé ici : on le remet, sauf si une autre app l'affiche
    /// déjà. Dans ce cas on attend qu'elle se ferme, sans rien lui prendre.
    private func resumeIfFree() {
        guard !isOn, engine != nil, defaults.bool(forKey: Keys.isOn), currentOtherHost() == nil else { return }
        setOn(true)
    }

    /// Recopie l'état du moteur pour les vues.
    private func reflect() {
        guard let engine else { return }
        selectedID = engine.scene.id
        mode = engine.mode
        status = engine.status
        followsSun = engine.followsSun
        dawn = engine.hour(for: .dawn)
        dusk = engine.hour(for: .dusk)
    }

    private func loadThumbnails() {
        for scene in catalog?.scenes ?? [] {
            Task {
                guard let url = await library.thumbnail(for: scene), let image = NSImage(contentsOf: url) else { return }
                thumbnails[scene.id] = image
            }
        }
    }

    // MARK: Décors

    /// Clic sur un décor : on l'affiche, en le téléchargeant d'abord s'il le
    /// faut. Tant qu'une autre app gère le fond, on le prépare seulement :
    /// prendre la main reste un geste à part (« Gérer ici »).
    func choose(_ decor: Decor) {
        let takesOver = isOn || otherHostName == nil
        guard decor.isInstalled else {
            install(decor.scene, thenShow: takesOver)
            return
        }
        engine?.select(decor.scene.info)
        if takesOver { setOn(true) }
    }

    func update(_ decor: Decor) { install(decor.scene, thenShow: false) }

    func updateAll() {
        for decor in decors where decor.availability == .updateAvailable { update(decor) }
    }

    private func install(_ scene: PublishedScene, thenShow: Bool) {
        guard !downloading.contains(scene.id) else { return }
        downloading.insert(scene.id)
        problem = nil
        setProgress(0, for: scene.id)
        Task {
            do {
                try await library.install(scene) { value in
                    Task { @MainActor in self.setProgress(value, for: scene.id) }
                }
                downloading.remove(scene.id)
                rebuild()
                // Les fichiers du décor affiché viennent d'être remplacés.
                if engine?.scene.id == scene.id { engine?.reloadScene() }
                if thenShow, let decor = decors.first(where: { $0.id == scene.id }) { choose(decor) }
            } catch {
                downloading.remove(scene.id)
                problem = (error as? SceneLibrary.Failure)?.message ?? "Téléchargement de « \(scene.title) » interrompu."
                rebuild()
            }
        }
    }

    private func setProgress(_ value: Double, for id: String) {
        // Un dernier pourcentage peut arriver après la fin : on l'ignore.
        guard downloading.contains(id), let index = decors.firstIndex(where: { $0.id == id }) else { return }
        decors[index].progress = value
    }

    /// Supprime les fichiers d'un décor ; il reste proposé au téléchargement.
    func remove(_ decor: Decor) {
        do {
            try library.remove(decor.id)
        } catch {
            problem = "Impossible de supprimer « \(decor.scene.title) »."
        }
        rebuild()
    }

    // MARK: Réglages

    /// Geste de l'utilisateur : allumer ici fait céder l'app OtterScreen si
    /// elle gérait le fond.
    func setOn(_ on: Bool) {
        if on {
            guard let engine else { return }
            engine.start()
            dismissStandalone()
        } else {
            engine?.stop()
        }
        isOn = on
        defaults.set(on, forKey: Keys.isOn)
        reflect()
        lookForOtherHost()
    }

    /// L'app OtterScreen vient de reprendre la main : on s'efface pour de bon.
    private func displaced() {
        isOn = false
        defaults.set(false, forKey: Keys.isOn)
        reflect()
        lookForOtherHost()
    }

    var isAnimated: Bool { mode.isAnimated }

    var phase: Phase {
        switch mode {
        case .adaptive, .stillAutomatic: return .automatic
        case .animatedDay, .stillDay: return .day
        case .animatedNight, .stillNight: return .night
        }
    }

    func setAnimated(_ animated: Bool) { setMode(animated: animated, phase: phase) }
    func setPhase(_ phase: Phase) { setMode(animated: isAnimated, phase: phase) }

    private func setMode(animated: Bool, phase: Phase) {
        let mode: DisplayMode
        switch (animated, phase) {
        case (true, .automatic): mode = .adaptive
        case (true, .day): mode = .animatedDay
        case (true, .night): mode = .animatedNight
        case (false, .automatic): mode = .stillAutomatic
        case (false, .day): mode = .stillDay
        case (false, .night): mode = .stillNight
        }
        engine?.select(mode)
    }

    /// Suivre le soleil demande la position du Mac : macOS pose la question
    /// au premier passage.
    func toggleSun() { engine?.toggleSun() }

    func setHour(_ hour: Double, for schedule: Schedule) { engine?.setHour(hour, for: schedule) }

    // MARK: Autre app

    private var standaloneApps: [NSRunningApplication] {
        Self.standaloneIdentifiers.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
    }

    /// Un moteur annoncé par une autre app, ou l'app OtterScreen en marche :
    /// ses versions d'avant la règle du moteur unique n'annoncent rien.
    private func currentOtherHost() -> String? {
        ScreenEngine.otherHost()?.name ?? standaloneApps.first?.localizedName
    }

    private func lookForOtherHost() {
        otherHostName = currentOtherHost()
        resumeIfFree()
    }

    /// Après avoir pris la main : l'app OtterScreen à jour s'est retirée
    /// d'elle-même à l'annonce du moteur ; une ancienne version ne le sait
    /// pas, on la ferme.
    private func dismissStandalone() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isOn else { return }
                for app in self.standaloneApps { app.terminate() }
            }
        }
    }
}
