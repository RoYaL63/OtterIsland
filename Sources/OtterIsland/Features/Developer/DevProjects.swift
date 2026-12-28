import Foundation

/// Le dépôt distant d'un projet, d'après l'URL de son `origin`.
struct GitRemote: Equatable, Sendable {
    let host: String
    let owner: String
    let repository: String

    var slug: String { owner + "/" + repository }

    /// Page du dépôt. `nil` quand l'hôte est un alias de `~/.ssh/config`
    /// (`git@github-perso:moi/depot`) : on ne sait pas à quel site il mène.
    var webURL: URL? {
        guard host.contains(".") else { return nil }
        return URL(string: "https://\(host)/\(owner)/\(repository)")
    }

    var pullRequestsURL: URL? { webURL?.appendingPathComponent("pulls") }

    /// `https://github.com/moi/depot.git`, `git@github.com:moi/depot.git`,
    /// `ssh://git@github.com/moi/depot` : même dépôt, trois écritures.
    init?(url: String) {
        var rest = url.trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix(".git") { rest = String(rest.dropLast(4)) }
        var host: String
        var path: String
        if let scheme = rest.range(of: "://") {
            let afterScheme = rest[scheme.upperBound...]
            guard let slash = afterScheme.firstIndex(of: "/") else { return nil }
            host = String(afterScheme[..<slash])
            path = String(afterScheme[afterScheme.index(after: slash)...])
        } else if let colon = rest.firstIndex(of: ":") {
            host = String(rest[..<colon])
            path = String(rest[rest.index(after: colon)...])
        } else {
            return nil
        }
        // « git@ », « utilisateur:motdepasse@ », port : rien de cela n'est l'hôte.
        if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        if let port = host.firstIndex(of: ":") { host = String(host[..<port]) }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 2, !host.isEmpty else { return nil }
        self.host = host.lowercased()
        // GitLab range les dépôts dans des sous-groupes : tout ce qui précède
        // le nom du dépôt fait partie du propriétaire.
        self.owner = parts.dropLast().joined(separator: "/")
        self.repository = parts[parts.count - 1]
    }
}

/// Un dossier de travail de ce Mac : un dépôt git le plus souvent, sinon un
/// simple dossier où Claude Code a été lancé (`branch` et `remote` sont alors vides).
struct DevProject: Identifiable, Equatable, Sendable {
    /// Racine du dépôt, ou le dossier lui-même.
    let path: String
    let name: String
    let branch: String?
    let remote: GitRemote?
    let lastActivity: Date

    var id: String { path }
}

/// Retrouve les dossiers sur lesquels on travaille, sans rien demander.
///
/// Trois sources : les dossiers où Claude Code a été lancé (ses journaux de
/// session notent le dossier de travail), les dossiers de code habituels
/// (`~/Developer`, `~/Projects`…) et ceux ajoutés dans Réglages ›
/// Fonctionnalités. Les dépôts sont lus directement dans
/// `.git` — pas de `git` lancé, donc rien de lent ni de fenêtre d'installation
/// des outils d'Apple.
enum DevProjectScanner {
    static func scan(limit: Int = 12) -> [DevProject] {
        var activity: [String: Date] = [:]
        let chosen = UserDefaults.standard.stringArray(forKey: OtterSettings.developerProjectFoldersKey) ?? []
        for (root, date) in claudeCodeRoots() + codeFolderRoots(extra: chosen) {
            activity[root] = max(activity[root] ?? .distantPast, date)
        }
        return activity
            .compactMap { project(at: $0.key, seen: $0.value) }
            .sorted { $0.lastActivity > $1.lastActivity }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: Sources

    /// `~/.claude/projects/<dossier>/<session>.jsonl` : chaque ligne porte le
    /// dossier de travail (`cwd`). Le nom du dossier, lui, ne permet pas de
    /// le retrouver (les « / » y sont remplacés par des tirets).
    private static func claudeCodeRoots() -> [(String, Date)] {
        let base = URL(fileURLWithPath: NSHomeDirectory() + "/.claude/projects", isDirectory: true)
        let manager = FileManager.default
        guard let folders = try? manager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return [] }
        var roots: [(String, Date)] = []
        for folder in folders {
            guard let sessions = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            let newest = sessions
                .filter { $0.pathExtension == "jsonl" }
                .compactMap { url -> (URL, Date)? in
                    guard let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return nil }
                    return (url, date)
                }
                .max { $0.1 < $1.1 }
            guard let (session, date) = newest, let cwd = workingDirectory(in: session),
                  let root = repositoryRoot(for: cwd) ?? plainFolder(cwd) else { continue }
            roots.append((root, date))
        }
        return roots
    }

    private static func workingDirectory(in session: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: session) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 64 * 1024) else { return nil }
        let text = String(decoding: head, as: UTF8.self)
        guard let match = text.range(of: #""cwd"\s*:\s*"((?:[^"\\]|\\.)*)""#, options: .regularExpression) else { return nil }
        // La valeur est une chaîne JSON (« \/ », « \u00e9 ») : on la laisse décoder.
        let pair = text[match]
        guard let colon = pair.firstIndex(of: ":") else { return nil }
        let literal = pair[pair.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return (try? JSONSerialization.jsonObject(with: Data(literal.utf8), options: .fragmentsAllowed)) as? String
    }

    /// `extra` : dossiers choisis par l'utilisateur. Un dossier qui est
    /// lui-même un dépôt compte comme projet ; sinon ce sont ses sous-dossiers.
    private static func codeFolderRoots(extra: [String]) -> [(String, Date)] {
        let home = NSHomeDirectory()
        let manager = FileManager.default
        var roots: [(String, Date)] = []
        let usual = ["Developer", "Projects", "Projets", "Code", "dev", "src", "repos", "Documents/GitHub"].map { home + "/" + $0 }
        for base in usual + extra {
            if manager.fileExists(atPath: base + "/.git") {
                roots.append((base, .distantPast))
                continue
            }
            for child in (try? manager.contentsOfDirectory(atPath: base)) ?? [] where !child.hasPrefix(".") {
                let path = base + "/" + child
                if manager.fileExists(atPath: path + "/.git") { roots.append((path, .distantPast)) }
            }
        }
        return roots
    }

    /// Remonte jusqu'au dossier qui porte `.git`. Un worktree de Claude Code
    /// (`…/.claude/worktrees/x`) est rattaché à son dépôt.
    private static func repositoryRoot(for cwd: String) -> String? {
        var path = cwd
        if let marker = path.range(of: "/.claude/worktrees/") { path = String(path[..<marker.lowerBound]) }
        let home = NSHomeDirectory()
        var url = URL(fileURLWithPath: path).standardizedFileURL
        while url.path.count > 1, url.path != home {
            if FileManager.default.fileExists(atPath: url.path + "/.git") { return url.path }
            url.deleteLastPathComponent()
        }
        return nil
    }

    /// Un dossier sans dépôt git compte aussi, s'il existe encore et que c'est
    /// bien un dossier de travail : ni le dossier personnel entier, ni les
    /// espaces temporaires que l'app Claude crée pour ses propres sessions.
    private static func plainFolder(_ cwd: String) -> String? {
        let path = URL(fileURLWithPath: cwd).standardizedFileURL.path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue,
              path != NSHomeDirectory(), path.hasPrefix(NSHomeDirectory() + "/") else { return nil }
        let excluded = ["/Library/", "/.claude/", "/.Trash/", "/.cache/"]
        return excluded.contains { path.contains($0) } ? nil : path
    }

    // MARK: Lecture d'un dépôt

    private static func project(at root: String, seen: Date) -> DevProject? {
        guard let directories = gitDirectories(for: root) else {
            return DevProject(path: root, name: (root as NSString).lastPathComponent,
                              branch: nil, remote: nil, lastActivity: seen)
        }
        let config = GitConfigFile.parse(directories.common + "/config")
        let remoteURL = config["remote \"origin\""]?["url"]
            ?? config.first { $0.key.hasPrefix("remote ") }?.value["url"]
        var lastActivity = seen
        for file in [directories.git + "/index", directories.git + "/HEAD"] {
            if let date = (try? FileManager.default.attributesOfItem(atPath: file))?[.modificationDate] as? Date {
                lastActivity = max(lastActivity, date)
            }
        }
        return DevProject(path: root, name: (root as NSString).lastPathComponent,
                          branch: branch(in: directories.git),
                          remote: remoteURL.flatMap(GitRemote.init(url:)),
                          lastActivity: lastActivity)
    }

    /// `.git` est un dossier, ou — pour un worktree ou un sous-module — un
    /// fichier qui pointe vers le vrai dossier ; la configuration commune est
    /// alors un cran plus loin (`commondir`).
    private static func gitDirectories(for root: String) -> (git: String, common: String)? {
        let dotGit = root + "/.git"
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue { return (dotGit, dotGit) }
        guard let pointer = try? String(contentsOfFile: dotGit, encoding: .utf8),
              let range = pointer.range(of: "gitdir:") else { return nil }
        let target = pointer[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        let git = resolve(target, against: root)
        if let common = try? String(contentsOfFile: git + "/commondir", encoding: .utf8) {
            return (git, resolve(common.trimmingCharacters(in: .whitespacesAndNewlines), against: git))
        }
        return (git, git)
    }

    private static func resolve(_ path: String, against base: String) -> String {
        path.hasPrefix("/") ? path : URL(fileURLWithPath: base).appendingPathComponent(path).standardizedFileURL.path
    }

    private static func branch(in gitDirectory: String) -> String? {
        guard let head = try? String(contentsOfFile: gitDirectory + "/HEAD", encoding: .utf8) else { return nil }
        let value = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = value.range(of: "ref: refs/heads/") { return String(value[range.upperBound...]) }
        // HEAD détachée : le début de l'empreinte du commit.
        return String(value.prefix(7))
    }
}
