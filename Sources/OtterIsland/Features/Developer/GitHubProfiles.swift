import Foundation

/// Un compte connecté à la ligne de commande de GitHub (`gh`).
struct GitHubProfile: Identifiable, Equatable, Sendable {
    let login: String
    let host: String
    let isActive: Bool

    var id: String { host + "/" + login }
}

/// Lecture et bascule des comptes de `gh`.
///
/// Tout passe par `gh` lui-même : OtterIsland ne lit, ne voit ni ne stocke
/// aucun jeton (ils restent dans le trousseau, où `gh` les a rangés). La
/// bascule est celle de `gh auth switch` : le compte actif sert ensuite aux
/// commandes `gh` et, si `gh` est l'assistant d'identification de git (le
/// réglage de `gh auth setup-git`), aux `git push` en HTTPS.
enum GitHubCLI {
    enum State: Equatable, Sendable {
        /// `gh` n'est pas installé.
        case missing
        case profiles([GitHubProfile])
    }

    static func state() -> State {
        guard let gh = DevShell.locate("gh") else { return .missing }
        // `--json hosts` ne renvoie jamais les jetons (il faudrait `--show-token`).
        guard let result = DevShell.run(gh, ["auth", "status", "--json", "hosts"]),
              let data = result.output.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hosts = root["hosts"] as? [String: Any] else {
            return .profiles(legacyProfiles(gh))
        }
        var profiles: [GitHubProfile] = []
        for (host, value) in hosts.sorted(by: { $0.key < $1.key }) {
            for entry in (value as? [[String: Any]]) ?? [] {
                guard let login = entry["login"] as? String, (entry["state"] as? String ?? "success") == "success" else { continue }
                profiles.append(GitHubProfile(login: login, host: host, isActive: entry["active"] as? Bool ?? false))
            }
        }
        // `gh` liste le compte actif en premier : sans tri, les pastilles
        // changeraient de place à chaque bascule.
        profiles.sort { ($0.host, $0.login.lowercased()) < ($1.host, $1.login.lowercased()) }
        return .profiles(profiles)
    }

    /// Versions de `gh` d'avant `--json` : on lit la sortie destinée aux
    /// humains, en anglais quelle que soit la langue du système.
    private static func legacyProfiles(_ gh: String) -> [GitHubProfile] {
        guard let result = DevShell.run(gh, ["auth", "status"]) else { return [] }
        var profiles: [GitHubProfile] = []
        var pending: (login: String, host: String)?
        func flush(active: Bool) {
            if let pending { profiles.append(GitHubProfile(login: pending.login, host: pending.host, isActive: active)) }
            pending = nil
        }
        for line in result.output.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ").map(String.init)
            if let index = words.firstIndex(of: "account"), index + 1 < words.count,
               let to = words.firstIndex(of: "to"), to + 1 < words.count {
                flush(active: false)
                pending = (words[index + 1], words[to + 1])
            } else if line.contains("Active account:") {
                flush(active: line.contains("true"))
            }
        }
        flush(active: false)
        return profiles
    }

    /// Bascule le compte actif. Renvoie le message de `gh` en cas d'échec.
    static func switchTo(_ profile: GitHubProfile) -> String? {
        guard let gh = DevShell.locate("gh") else { return "gh est introuvable." }
        guard let result = DevShell.run(gh, ["auth", "switch", "--hostname", profile.host, "--user", profile.login]) else {
            return "Impossible de lancer gh."
        }
        return result.succeeded ? nil : result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nom qui signe les commits (`user.name` global), lu dans le fichier.
    static func commitName() -> String? {
        let home = NSHomeDirectory()
        for path in [home + "/.gitconfig", home + "/.config/git/config"] {
            if let name = GitConfigFile.parse(path)["user"]?["name"], !name.isEmpty { return name }
        }
        return nil
    }
}
