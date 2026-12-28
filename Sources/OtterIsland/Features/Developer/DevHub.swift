import AppKit
import Combine

/// Un terminal dans lequel ouvrir un projet.
struct DevTerminal: Identifiable, Equatable {
    let bundleID: String
    let name: String

    var id: String { bundleID }

    static let fallback = DevTerminal(bundleID: "com.apple.Terminal", name: "Terminal")

    private static let known = [
        fallback,
        DevTerminal(bundleID: "com.googlecode.iterm2", name: "iTerm"),
        DevTerminal(bundleID: "dev.warp.Warp-Stable", name: "Warp"),
        DevTerminal(bundleID: "com.mitchellh.ghostty", name: "Ghostty"),
        DevTerminal(bundleID: "net.kovidgoyal.kitty", name: "kitty"),
        DevTerminal(bundleID: "org.alacritty", name: "Alacritty"),
        DevTerminal(bundleID: "com.github.wez.wezterm", name: "WezTerm"),
    ]

    /// Ceux qui sont installés sur ce Mac (le Terminal d'Apple l'est toujours).
    @MainActor
    static var installed: [DevTerminal] {
        known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }
}

/// État de l'onglet Développeur : profils GitHub, projets, connexions, outils.
///
/// Rien ne tourne tant que l'onglet n'est pas affiché. Chaque lecture part en
/// arrière-plan (elles lancent `gh`, `lsof`, `ps`…) et revient sur le fil
/// principal ; seules les connexions sont relues en continu, parce qu'un
/// serveur ou une session ssh apparaît et disparaît sans prévenir.
@MainActor
final class DevHub: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case projects, connections, tools

        var id: String { rawValue }

        var title: String {
            switch self {
            case .projects: return "Projets"
            case .connections: return "Connexions"
            case .tools: return "Outils"
            }
        }
    }

    /// `nil` tant que `gh` n'a pas répondu.
    @Published private(set) var github: GitHubCLI.State?
    @Published private(set) var commitName: String?
    /// Identifiant du profil vers lequel on bascule, le temps que `gh` réponde.
    @Published private(set) var switchingTo: String?
    /// Ce que `gh` a répondu quand une bascule a échoué.
    @Published var message: String?

    @Published private(set) var projects: [DevProject]?
    @Published private(set) var sshHosts: [SSHHost] = []
    @Published private(set) var activeSSH: Set<String> = []
    @Published private(set) var servers: [LocalServer] = []
    @Published private(set) var connectionsLoaded = false
    @Published private(set) var tools: [DevTool]?
    @Published private(set) var isRefreshing = false

    private var section: Section = .projects
    private var timer: Timer?
    private var pending = 0
    /// Aperçu de design : les données sont fournies, rien n'est lu sur le Mac.
    private let isPreview: Bool

    init() { isPreview = false }

    /// Pour les aperçus de design et les images du site : des comptes et des
    /// projets inventés, jamais ceux de la machine qui fait le rendu.
    init(previewProfiles: [GitHubProfile], commitName: String, projects: [DevProject]) {
        isPreview = true
        github = .profiles(previewProfiles)
        self.commitName = commitName
        self.projects = projects
    }

    var profiles: [GitHubProfile] {
        if case .profiles(let profiles) = github { return profiles }
        return []
    }

    var activeProfile: GitHubProfile? { profiles.first(where: \.isActive) }

    // MARK: Cycle de vie

    func start(_ section: Section) {
        self.section = section
        guard !isPreview else { return }
        refreshProfiles()
        refreshSection()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.section == .connections else { return }
                self.refreshConnections()
            }
        }
    }

    func show(_ section: Section) {
        self.section = section
        guard !isPreview else { return }
        refreshSection()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Bouton ↻ : les profils (un terminal a pu basculer entre-temps) et la vue affichée.
    func refresh() {
        guard !isPreview else { return }
        refreshProfiles()
        refreshSection(force: true)
    }

    private func refreshSection(force: Bool = false) {
        switch section {
        case .projects:
            refreshProjects()
        case .connections:
            refreshConnections()
        case .tools:
            // Les versions ne changent pas d'une minute à l'autre : une lecture
            // par ouverture de l'île suffit, sauf demande.
            if tools == nil || force { refreshTools() }
        }
    }

    // MARK: Lectures

    private func load<Value: Sendable>(_ work: @escaping @Sendable () -> Value,
                                       then apply: @escaping @MainActor @Sendable (DevHub, Value) -> Void) {
        pending += 1
        isRefreshing = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let value = work()
            Task { @MainActor [weak self] in
                guard let self else { return }
                apply(self, value)
                self.pending -= 1
                self.isRefreshing = self.pending > 0
            }
        }
    }

    private func refreshProfiles() {
        load({ (GitHubCLI.state(), GitHubCLI.commitName()) }) { hub, result in
            hub.github = result.0
            hub.commitName = result.1
        }
    }

    private func refreshProjects() {
        load({ DevProjectScanner.scan() }) { hub, projects in hub.projects = projects }
    }

    private func refreshConnections() {
        load({ (DevConnectionsScanner.sshHosts(), DevConnectionsScanner.activeSSHTargets(), DevConnectionsScanner.localServers()) }) { hub, result in
            hub.sshHosts = result.0
            hub.activeSSH = result.1
            hub.servers = result.2
            hub.connectionsLoaded = true
        }
    }

    private func refreshTools() {
        load({ DevToolScanner.scan() }) { hub, tools in hub.tools = tools }
    }

    // MARK: Profils GitHub

    func switchTo(_ profile: GitHubProfile) {
        guard !profile.isActive, switchingTo == nil else { return }
        switchingTo = profile.id
        message = nil
        load({ (GitHubCLI.switchTo(profile), GitHubCLI.state()) }) { hub, result in
            hub.switchingTo = nil
            hub.message = result.0
            hub.github = result.1
        }
    }

    /// Le profil connecté qui possède ce dépôt, s'il n'est pas le profil actif :
    /// pousser échouerait (ou partirait sous le mauvais nom).
    func owner(of project: DevProject) -> GitHubProfile? {
        guard let remote = project.remote else { return nil }
        let owner = profiles.first {
            $0.host.caseInsensitiveCompare(remote.host) == .orderedSame
                && $0.login.caseInsensitiveCompare(remote.owner) == .orderedSame
        }
        return owner?.isActive == false ? owner : nil
    }

    func isActive(_ host: SSHHost) -> Bool {
        activeSSH.contains(host.alias) || host.hostName.map(activeSSH.contains) == true
    }

    // MARK: Actions

    func openTerminal(at path: String, bundleID: String) {
        let workspace = NSWorkspace.shared
        guard let terminal = workspace.urlForApplication(withBundleIdentifier: bundleID)
                ?? workspace.urlForApplication(withBundleIdentifier: DevTerminal.fallback.bundleID) else { return }
        workspace.open([URL(fileURLWithPath: path, isDirectory: true)], withApplicationAt: terminal,
                       configuration: NSWorkspace.OpenConfiguration())
    }

    func open(_ url: URL?) {
        if let url { NSWorkspace.shared.open(url) }
    }

    func stop(_ server: LocalServer) {
        DevConnectionsScanner.stop(server)
        // Le temps qu'il rende son port, puis on relit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refreshConnections() }
    }
}
