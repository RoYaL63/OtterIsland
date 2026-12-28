import Darwin
import Foundation

/// Une entrée `Host` de `~/.ssh/config`.
struct SSHHost: Identifiable, Equatable, Sendable {
    let alias: String
    let hostName: String?
    let user: String?

    var id: String { alias }

    /// `utilisateur@machine`, quand le fichier le dit.
    var destination: String? {
        guard let hostName else { return user }
        return user.map { $0 + "@" + hostName } ?? hostName
    }

    /// `ssh://alias` : le terminal par défaut ouvre la session, et ssh
    /// retrouve l'alias dans sa configuration. Seulement pour un alias qui
    /// tient dans une URL telle quelle.
    var url: URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))
        guard !alias.isEmpty, alias.unicodeScalars.allSatisfy(allowed.contains), !alias.hasPrefix("-") else { return nil }
        return URL(string: "ssh://" + alias)
    }
}

/// Un processus de l'utilisateur qui écoute sur un port : un serveur de
/// développement, une base de données locale…
struct LocalServer: Identifiable, Equatable, Sendable {
    let pid: Int32
    let port: Int
    /// Nom de l'exécutable (`node`, `postgres`).
    let process: String
    /// Dossier d'où il a été lancé : c'est lui qui dit de quel projet il s'agit.
    let folder: String?

    var id: String { "\(pid):\(port)" }
    var url: URL? { URL(string: "http://localhost:\(port)") }
}

enum DevConnectionsScanner {
    // MARK: Hôtes SSH

    static func sshHosts() -> [SSHHost] {
        var hosts: [SSHHost] = []
        var seen = Set<String>()
        readSSHConfig(NSHomeDirectory() + "/.ssh/config", depth: 0, into: &hosts, seen: &seen)
        return hosts
    }

    /// Ne lit que `Host`, `HostName`, `User` et `Include` : aucune clé, aucun
    /// chemin de clé. Les motifs (`*`, `?`, `!`) ne sont pas des machines.
    private static func readSSHConfig(_ path: String, depth: Int, into hosts: inout [SSHHost], seen: inout Set<String>) {
        guard depth < 3, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        var aliases: [String] = []
        var hostName: String?
        var user: String?
        func flush() {
            for alias in aliases where seen.insert(alias).inserted {
                hosts.append(SSHHost(alias: alias, hostName: hostName, user: user))
            }
            aliases = []
            hostName = nil
            user = nil
        }
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            // « Clé valeur » ou « Clé=valeur ».
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true) { $0 == " " || $0 == "\t" || $0 == "=" }
            guard parts.count == 2 else { continue }
            let key = parts[0].lowercased()
            let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t=\""))
            switch key {
            case "host":
                flush()
                aliases = value.split(whereSeparator: \.isWhitespace).map(String.init)
                    .filter { !$0.contains("*") && !$0.contains("?") && !$0.hasPrefix("!") }
            case "match":
                flush()
            case "hostname":
                if hostName == nil { hostName = value }
            case "user":
                if user == nil { user = value }
            case "include":
                flush()
                for pattern in value.split(whereSeparator: \.isWhitespace) {
                    for file in expand(String(pattern)) {
                        readSSHConfig(file, depth: depth + 1, into: &hosts, seen: &seen)
                    }
                }
            default:
                break
            }
        }
        flush()
    }

    /// Chemin d'un `Include` : relatif à `~/.ssh`, `~` et jokers acceptés.
    private static func expand(_ pattern: String) -> [String] {
        var path = (pattern as NSString).expandingTildeInPath
        if !path.hasPrefix("/") { path = NSHomeDirectory() + "/.ssh/" + path }
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(path, 0, nil, &result) == 0, let paths = result.gl_pathv else { return [] }
        return (0..<Int(result.gl_pathc)).compactMap { paths[$0].map { String(cString: $0) } }
    }

    /// Machines vers lesquelles une session `ssh` est ouverte en ce moment
    /// (telles que tapées : alias ou nom de machine, sans l'utilisateur).
    static func activeSSHTargets() -> Set<String> {
        guard let result = DevShell.run("/bin/ps", ["-U", String(getuid()), "-o", "args="], timeout: 3) else { return [] }
        // Options de ssh qui prennent une valeur : le mot suivant n'est pas la machine.
        let withValue: Set<Character> = ["B", "b", "c", "D", "E", "e", "F", "I", "i", "J", "L", "l", "m", "O", "o", "p", "Q", "R", "S", "W", "w"]
        var targets = Set<String>()
        for line in result.output.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ").map(String.init)
            guard let command = words.first, (command as NSString).lastPathComponent == "ssh" else { continue }
            var index = 1
            while index < words.count {
                let word = words[index]
                if word.hasPrefix("-") {
                    if word.count == 2, let flag = word.last, withValue.contains(flag) { index += 1 }
                    index += 1
                    continue
                }
                let host = word.split(separator: "@").last.map(String.init) ?? word
                targets.insert(host)
                break
            }
        }
        return targets
    }

    // MARK: Serveurs locaux

    /// Les ports en écoute de l'utilisateur, moins le bruit : les apps
    /// (Spotify, Claude…) et le système en ouvrent beaucoup pour leur usage
    /// interne, et les ports au-delà de 49 152 sont attribués au hasard.
    /// Il reste ce qu'on a lancé soi-même depuis un terminal.
    static func localServers() -> [LocalServer] {
        guard let result = DevShell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-u", String(getuid()), "-Fpn"], timeout: 4) else { return [] }
        var servers: [String: LocalServer] = [:]
        var pid: Int32?
        for line in result.output.split(whereSeparator: \.isNewline) {
            guard let kind = line.first else { continue }
            let value = line.dropFirst()
            if kind == "p" {
                pid = Int32(value)
            } else if kind == "n", let pid, let colon = value.lastIndex(of: ":"),
                      let port = Int(value[value.index(after: colon)...]), port < 49_152 {
                guard let path = executablePath(pid), isUserLaunched(path) else { continue }
                let server = LocalServer(pid: pid, port: port, process: (path as NSString).lastPathComponent,
                                         folder: workingDirectory(pid).map { ($0 as NSString).lastPathComponent })
                servers[server.id] = server
            }
        }
        return servers.values.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    private static func isUserLaunched(_ path: String) -> Bool {
        if path.lowercased().contains("docker") { return true }
        // Une app, sauf les interpréteurs livrés dans un framework : Python
        // tourne depuis « Python.framework/…/Python.app », et c'est bien lui
        // qui sert un Django ou un FastAPI lancé au terminal.
        if path.contains(".app/"), !path.contains(".framework/") { return false }
        return !["/System/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    private static func executablePath(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func workingDirectory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty || path == "/" ? nil : path
    }

    /// Demande au serveur de s'arrêter proprement (comme ⌃C).
    static func stop(_ server: LocalServer) {
        kill(server.pid, SIGTERM)
    }
}

/// Un outil en ligne de commande et sa version.
struct DevTool: Identifiable, Equatable, Sendable {
    let name: String
    let version: String

    var id: String { name }
}

enum DevToolScanner {
    private static let tools: [(name: String, arguments: [String])] = [
        ("git", ["--version"]), ("gh", ["--version"]), ("node", ["--version"]), ("npm", ["--version"]),
        ("pnpm", ["--version"]), ("bun", ["--version"]), ("deno", ["--version"]), ("python3", ["--version"]),
        ("swift", ["--version"]), ("go", ["version"]), ("cargo", ["--version"]), ("docker", ["--version"]),
        ("brew", ["--version"]),
    ]

    /// Les outils installés, lancés en parallèle (chacun répond en quelques
    /// dizaines de millisecondes, mais ils sont une douzaine).
    static func scan() -> [DevTool] {
        let found = Found()
        DispatchQueue.concurrentPerform(iterations: tools.count) { index in
            let tool = tools[index]
            guard let path = DevShell.locate(tool.name),
                  let result = DevShell.run(path, tool.arguments, timeout: 5,
                                            environment: ["HOMEBREW_NO_AUTO_UPDATE": "1"]),
                  let version = version(in: result.output) else { return }
            found.add(DevTool(name: tool.name, version: version), at: index)
        }
        return found.ordered
    }

    /// Le premier numéro de version de la sortie. Swift annonce d'abord celui
    /// de son pilote (`swift-driver version: 1.x`) : on vise « Swift version ».
    private static func version(in output: String) -> String? {
        let pattern = #"\d+\.\d+(\.\d+)?"#
        var text = Substring(output)
        if let marker = output.range(of: "Swift version ") { text = output[marker.upperBound...] }
        return text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
    }

    private final class Found: @unchecked Sendable {
        private let lock = NSLock()
        private var tools: [Int: DevTool] = [:]

        func add(_ tool: DevTool, at index: Int) {
            lock.lock()
            tools[index] = tool
            lock.unlock()
        }

        var ordered: [DevTool] { tools.sorted { $0.key < $1.key }.map(\.value) }
    }
}
