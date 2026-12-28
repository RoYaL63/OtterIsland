import SwiftUI

/// Onglet Développeur.
/// ┌───────────────────────────────────────────────┐
/// │ (EcotterCube ✓) (RoYaL63)     commits : A. M. │  profil GitHub, toujours là
/// │ [Projets] [Connexions] [Outils]             ↻ │
/// │ OtterIsland            ⚠ dépôt de RoYaL63  ⌨ ↗ │  la vue choisie, qui défile
/// └───────────────────────────────────────────────┘
///
/// Le profil reste en haut des trois vues : c'est la question qu'on se pose
/// avant un `git push`, et la réponse doit se lire sans chercher.
struct DeveloperPanel: View {
    @ObservedObject var hub: DevHub
    @EnvironmentObject private var settings: OtterSettings
    @State private var section: DevHub.Section = .projects
    /// Serveur dont l'arrêt attend un second clic.
    @State private var stopCandidate: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            profileBar
            if let message = hub.message {
                Text(message)
                    .font(.otterMeta)
                    .foregroundStyle(Otter.warning)
                    .lineLimit(2)
                    .onTapGesture { hub.message = nil }
            }
            sectionBar
            ScrollView(.vertical, showsIndicators: false) {
                switch section {
                case .projects: projects
                case .connections: connections
                case .tools: tools
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { hub.start(section) }
        .onDisappear { hub.stop() }
        .onChange(of: section) { _, new in hub.show(new) }
    }

    // MARK: Profil GitHub

    @ViewBuilder
    private var profileBar: some View {
        HStack(spacing: 6) {
            switch hub.github {
            case nil:
                ProgressView().controlSize(.mini)
                hint("Lecture des comptes GitHub…")
            case .missing:
                hint("GitHub CLI (gh) n'est pas installé")
                OtterActionLink(title: "Installer", icon: "arrow.up.forward") {
                    hub.open(URL(string: "https://cli.github.com"))
                }
            case .profiles(let profiles) where profiles.isEmpty:
                hint("Aucun compte : lance « gh auth login » dans un terminal")
            case .profiles(let profiles):
                // Jusqu'à trois comptes, tout tient ; au-delà, les pastilles
                // défilent (un défilement prend toute la largeur : il ne
                // laisserait pas de place au nom des commits).
                if profiles.count > 3 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(profiles) { profile in profileChip(profile) }
                        }
                    }
                } else {
                    ForEach(profiles) { profile in profileChip(profile) }
                    Spacer(minLength: 6)
                    if let name = hub.commitName {
                        Text("commits : \(name)")
                            .font(.otterMeta)
                            .foregroundStyle(Otter.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help("Nom qui signe tes commits (user.name de git). La bascule de profil ne le change pas.")
                    }
                }
            }
        }
        .frame(height: 24)
    }

    private func profileChip(_ profile: GitHubProfile) -> some View {
        Button {
            hub.switchTo(profile)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 10, weight: .semibold))
                Text(profile.login).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize()
                if hub.switchingTo == profile.id {
                    ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
                } else if profile.isActive {
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(profile.isActive ? Otter.onAccent : Otter.textSecondary)
            .background(Capsule().fill(profile.isActive ? AnyShapeStyle(Otter.accentGradient) : AnyShapeStyle(Otter.chipFill)))
        }
        .buttonStyle(OtterPressStyle(scale: 0.95))
        .help(profile.isActive
              ? "Profil actif de gh sur \(profile.host)"
              : "Basculer gh sur \(profile.login) : tes prochains push et commandes gh partiront de ce compte")
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.otterLabel).foregroundStyle(Otter.textSecondary).lineLimit(1)
    }

    // MARK: Vues

    private var sectionBar: some View {
        HStack(spacing: 6) {
            ForEach(DevHub.Section.allCases) { candidate in
                Button {
                    section = candidate
                } label: {
                    Text(candidate.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(section == candidate ? Otter.textPrimary : Otter.textSecondary)
                        .background(Capsule().fill(section == candidate ? Otter.tileFillActive : Otter.chipFill))
                }
                .buttonStyle(OtterPressStyle(scale: 0.95))
            }
            Spacer(minLength: 4)
            Button {
                hub.refresh()
            } label: {
                Group {
                    if hub.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                    }
                }
                .frame(width: 20, height: 20)
                .foregroundStyle(Otter.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Relire")
        }
    }

    // MARK: Projets

    @ViewBuilder
    private var projects: some View {
        if let projects = hub.projects {
            if projects.isEmpty {
                OtterEmptyState(icon: "folder", title: "Aucun projet trouvé",
                                subtitle: "Les dossiers ouverts dans Claude Code et les dépôts de ~/Developer, ~/Projects… apparaissent ici.")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            } else {
                VStack(spacing: 5) {
                    ForEach(projects) { project in projectRow(project) }
                }
            }
        }
    }

    private func projectRow(_ project: DevProject) -> some View {
        let owner = hub.owner(of: project)
        return row {
            VStack(alignment: .leading, spacing: 1) {
                Text(project.name).font(.otterBody).foregroundStyle(Otter.textPrimary).lineLimit(1)
                if let owner {
                    Button {
                        hub.switchTo(owner)
                    } label: {
                        Label("dépôt de \(owner.login) · basculer", systemImage: "exclamationmark.triangle.fill")
                            .font(.otterMeta)
                            .foregroundStyle(Otter.warning)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help("Ce dépôt appartient à \(owner.login), qui n'est pas le profil actif. Clique pour basculer.")
                } else {
                    Text(subtitle(project)).font(.otterMeta).foregroundStyle(Otter.textTertiary).lineLimit(1).truncationMode(.middle)
                }
            }
        } actions: {
            OtterIconButton(icon: "terminal", help: "Ouvrir un terminal dans \(project.name)") {
                hub.openTerminal(at: project.path, bundleID: settings.developerTerminal)
            }
            if let url = project.remote?.webURL {
                OtterIconButton(icon: "arrow.up.forward.square", help: "Ouvrir \(project.remote?.slug ?? "le dépôt") dans le navigateur") {
                    hub.open(url)
                }
                OtterIconButton(icon: "arrow.triangle.pull", help: "Demandes de fusion du dépôt") {
                    hub.open(project.remote?.pullRequestsURL)
                }
            }
        }
    }

    private func subtitle(_ project: DevProject) -> String {
        if let remote = project.remote {
            return [remote.slug, project.branch].compactMap { $0 }.joined(separator: " · ")
        }
        if let branch = project.branch { return "dépôt local · " + branch }
        return (project.path as NSString).deletingLastPathComponent
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    // MARK: Connexions

    @ViewBuilder
    private var connections: some View {
        if hub.connectionsLoaded {
            VStack(alignment: .leading, spacing: 5) {
                heading("Serveurs locaux")
                if hub.servers.isEmpty {
                    note("Aucun serveur en écoute. Lance-en un (npm run dev, bun dev…) : il apparaît ici.")
                } else {
                    ForEach(hub.servers) { server in serverRow(server) }
                }
                heading("Hôtes SSH").padding(.top, 3)
                if hub.sshHosts.isEmpty {
                    note("Aucun hôte dans ~/.ssh/config.")
                } else {
                    ForEach(hub.sshHosts) { host in sshRow(host) }
                }
            }
        }
    }

    private func serverRow(_ server: LocalServer) -> some View {
        row {
            HStack(spacing: 7) {
                Circle().fill(Otter.positive).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text("localhost:\(String(server.port))").font(.otterValue).foregroundStyle(Otter.textPrimary)
                    Text([server.process, server.folder].compactMap { $0 }.joined(separator: " · "))
                        .font(.otterMeta).foregroundStyle(Otter.textTertiary).lineLimit(1)
                }
            }
        } actions: {
            OtterIconButton(icon: "safari", help: "Ouvrir http://localhost:\(String(server.port))") {
                hub.open(server.url)
            }
            // Arrêter un serveur ne se rattrape pas d'un clic : il en faut deux.
            let armed = stopCandidate == server.id
            OtterIconButton(icon: armed ? "checkmark" : "stop.fill", tint: armed ? Otter.warning : Otter.textPrimary,
                            help: armed ? "Clique encore pour arrêter \(server.process)" : "Arrêter ce serveur") {
                if armed {
                    stopCandidate = nil
                    hub.stop(server)
                } else {
                    stopCandidate = server.id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        if stopCandidate == server.id { stopCandidate = nil }
                    }
                }
            }
        }
    }

    private func sshRow(_ host: SSHHost) -> some View {
        let isActive = hub.isActive(host)
        return row {
            HStack(spacing: 7) {
                Circle().fill(isActive ? Otter.positive : Otter.ink(0.18)).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.alias).font(.otterBody).foregroundStyle(Otter.textPrimary).lineLimit(1)
                    if isActive {
                        Text("session ouverte").font(.otterMeta).foregroundStyle(Otter.positive)
                    } else if let destination = host.destination {
                        Text(destination).font(.otterMeta).foregroundStyle(Otter.textTertiary).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
        } actions: {
            if let url = host.url {
                OtterIconButton(icon: "terminal", help: "Ouvrir une session ssh vers \(host.alias)") {
                    hub.open(url)
                }
            }
        }
    }

    // MARK: Outils

    @ViewBuilder
    private var tools: some View {
        if let tools = hub.tools {
            if tools.isEmpty {
                OtterEmptyState(icon: "wrench.and.screwdriver", title: "Aucun outil trouvé",
                                subtitle: "git, node, bun, python… sont cherchés dans Homebrew et les dossiers habituels.")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                    ForEach(tools) { tool in
                        HStack(spacing: 4) {
                            Text(tool.name).font(.otterLabel).foregroundStyle(Otter.textSecondary).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(tool.version).font(.otterValue).foregroundStyle(Otter.textPrimary).lineLimit(1)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: Otter.Radius.small, style: .continuous).fill(Otter.tileFill))
                    }
                }
            }
        }
    }

    // MARK: Briques

    private func row<Content: View, Actions: View>(@ViewBuilder _ content: () -> Content,
                                                   @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 5) {
            content()
            Spacer(minLength: 4)
            actions()
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous).fill(Otter.tileFill))
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.otterMeta).tracking(Otter.trackingSmall).foregroundStyle(Otter.textTertiary)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.otterMeta).foregroundStyle(Otter.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 2)
    }
}
