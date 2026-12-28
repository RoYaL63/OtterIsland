import AppKit

/// Bascule clair / sombre de macOS, et extinction des écrans.
///
/// Le mode sombre passe par SkyLight (framework privé, le même appel que
/// Réglages Système) : immédiat, sans demande d'autorisation. Si le symbole
/// disparaît d'une future version de macOS, on se rabat sur AppleScript, qui
/// demandera l'autorisation Automatisation pour « System Events ».
@MainActor
final class SystemAppearance: ObservableObject {
    @Published private(set) var isDark = SystemAppearance.readIsDark()

    private typealias Setter = @convention(c) (Bool) -> Void

    private static let setter: Setter? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(handle, "SLSSetAppearanceThemeLegacy") else { return nil }
        return unsafeBitCast(symbol, to: Setter.self)
    }()

    init() {
        // macOS prévient toutes les apps quand l'apparence change, d'où
        // qu'elle vienne (Réglages, bascule automatique au coucher du soleil).
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.isDark = Self.readIsDark() }
        }
    }

    func toggle() {
        let dark = !Self.readIsDark()
        if let setter = Self.setter {
            setter(dark)
        } else {
            Self.run("/usr/bin/osascript", [
                "-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to \(dark)",
            ])
        }
        isDark = dark
    }

    /// Éteint tous les écrans tout de suite (le Mac reste allumé) : une touche
    /// ou un mouvement de souris les rallume.
    static func sleepDisplays() {
        run("/usr/bin/pmset", ["displaysleepnow"])
    }

    private static func readIsDark() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    private static func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }
}
