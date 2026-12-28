import Foundation

/// Lance les outils en ligne de commande de l'onglet Développeur.
///
/// Une app lancée depuis le Finder n'hérite pas du `PATH` du terminal : elle
/// ne voit ni Homebrew ni `~/.local/bin`. Plutôt que d'exécuter le shell de
/// l'utilisateur pour lui demander son `PATH` (lent, et qui rejoue tous ses
/// fichiers de démarrage), on cherche dans les dossiers d'installation usuels.
enum DevShell {
    static let searchPaths: [String] = {
        let home = NSHomeDirectory()
        var paths = [
            "/opt/homebrew/bin", "/usr/local/bin",
            home + "/.local/bin", home + "/.bun/bin", home + "/.cargo/bin", home + "/.volta/bin",
            home + "/.deno/bin", home + "/go/bin", home + "/Library/pnpm",
            home + "/.asdf/shims", home + "/.local/share/mise/shims", home + "/.fnm/aliases/default/bin",
            "/opt/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
        // nvm range chaque version de Node dans son dossier : on prend la plus récente.
        let nvm = home + "/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvm),
           let latest = versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedAscending }).last {
            paths.insert(nvm + "/" + latest + "/bin", at: 2)
        }
        return paths
    }()

    /// Les outils de `/usr/bin` (git, python3, swift) ne sont que des relais
    /// vers les outils de développement d'Apple. Sans eux, les lancer ouvre
    /// une fenêtre « Installer les outils de développement » : on s'abstient.
    static let hasAppleDeveloperTools: Bool = {
        FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git")
            || FileManager.default.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
    }()

    private static let appleStubs: Set<String> = ["git", "python3", "swift", "clang", "make"]

    static func locate(_ tool: String) -> String? {
        for directory in searchPaths {
            let candidate = directory + "/" + tool
            guard FileManager.default.isExecutableFile(atPath: candidate) else { continue }
            if directory == "/usr/bin", appleStubs.contains(tool), !hasAppleDeveloperTools { continue }
            return candidate
        }
        return nil
    }

    struct Result: Sendable {
        let status: Int32
        let output: String
        var succeeded: Bool { status == 0 }
    }

    /// Exécute et attend la fin. Bloquant : à appeler hors du fil principal.
    /// Sortie standard et sortie d'erreur sont réunies (plusieurs outils
    /// écrivent leur version sur la seconde).
    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 6,
                    environment extra: [String: String] = [:]) -> Result? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPaths.joined(separator: ":")
        environment.merge(extra) { _, new in new }
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        // Un outil qui attend une saisie ou le réseau ne doit pas figer l'onglet.
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        return Result(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}

/// Lecture minimale des fichiers de configuration de git (format INI) :
/// suffisante pour `user.name` et l'URL d'un dépôt distant, sans lancer git.
enum GitConfigFile {
    /// Valeurs par section, noms de section tels qu'écrits (`remote "origin"`),
    /// clés en minuscules.
    static func parse(_ path: String) -> [String: [String: String]] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
        var sections: [String: [String: String]] = [:]
        var current = ""
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                current = String(line[line.index(after: line.startIndex)..<end])
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            sections[current, default: [:]][key] = value
        }
        return sections
    }
}
