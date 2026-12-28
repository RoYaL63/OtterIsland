import Foundation
import IOKit

/// Santé de la batterie : usure, cycles, état et chargeur branché.
///
/// Deux sources, chacune pour ce qu'elle sait le mieux :
/// - le registre IOKit (`AppleSmartBattery`) pour les cycles, les capacités
///   en mAh et le chargeur — lecture directe, instantanée ;
/// - `system_profiler SPPowerDataType` pour la « capacité maximale » et
///   l'état tels que les affiche Réglages Système › Batterie. Apple calcule
///   ce pourcentage avec sa propre formule ; on le reprend tel quel plutôt
///   que d'afficher un chiffre qui différerait du sien. Repli sur
///   capacité nominale ÷ capacité d'origine si l'outil ne répond pas.
///
/// Ces valeurs bougent lentement (un cycle = 100 % de charge consommés) : on
/// les relit au lancement et quand on branche ou débranche, pas en continu.
struct BatteryHealth: Equatable, Sendable {
    /// État déclaré par macOS.
    enum Condition: Equatable, Sendable {
        case normal
        case serviceRecommended
        case unknown

        var label: String {
            switch self {
            case .normal: return "Normal"
            case .serviceRecommended: return "Réparation conseillée"
            case .unknown: return "Inconnu"
            }
        }
    }

    var cycleCount: Int?
    /// Capacité d'origine, en mAh.
    var designCapacity: Int?
    /// Ce que la batterie peut encore stocker aujourd'hui, en mAh.
    var nominalCapacity: Int?
    /// Capacité maximale par rapport à la batterie neuve, en %.
    var maximumCapacityPercent: Int?
    var condition: Condition = .unknown
    /// Puissance du chargeur branché, en watts.
    var adapterWatts: Int?
    /// Nom du chargeur (« 18W USB-C Power Adapter »).
    var adapterName: String?

    /// En dessous, Apple considère la batterie comme usée et peut proposer
    /// son remplacement.
    static let wornThreshold = 80

    var isWorn: Bool {
        condition == .serviceRecommended || (maximumCapacityPercent ?? 100) < Self.wornThreshold
    }

    // MARK: Lecture

    /// nil sur un Mac sans batterie (Mac mini, iMac, Mac Studio…).
    /// Lance un outil système : à appeler hors du thread principal.
    static func read() -> BatteryHealth? {
        guard var health = readRegistry() else { return nil }
        if let profile = readSystemProfiler() {
            health.maximumCapacityPercent = profile.maximumCapacity ?? health.maximumCapacityPercent
            health.condition = profile.condition ?? health.condition
            health.cycleCount = health.cycleCount ?? profile.cycleCount
        }
        return health
    }

    private static func readRegistry() -> BatteryHealth? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any]
        else { return nil }
        guard dict["BatteryInstalled"] as? Bool ?? true else { return nil }

        // Selon les modèles et les versions de macOS, les capacités en mAh
        // sont à la racine ou dans `BatteryData`.
        let data = dict["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? { (dict[key] as? Int) ?? (data[key] as? Int) }

        var health = BatteryHealth()
        health.cycleCount = int("CycleCount")
        health.designCapacity = int("DesignCapacity").flatMap { $0 > 0 ? $0 : nil }
        health.nominalCapacity = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity")
        if let design = health.designCapacity, let nominal = health.nominalCapacity {
            // Une batterie neuve peut dépasser légèrement sa capacité
            // d'origine : Apple plafonne à 100 %, on fait pareil.
            health.maximumCapacityPercent = min(100, Int((Double(nominal) / Double(design) * 100).rounded()))
        }

        if dict["ExternalConnected"] as? Bool == true,
           let adapter = dict["AdapterDetails"] as? [String: Any] {
            health.adapterWatts = (adapter["Watts"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            health.adapterName = adapter["Name"] as? String
        }
        return health
    }

    private struct Profile {
        var maximumCapacity: Int?
        var condition: Condition?
        var cycleCount: Int?
    }

    private static func readSystemProfiler() -> Profile? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let root = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              let entries = root["SPPowerDataType"] as? [[String: Any]],
              let info = entries.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first
        else { return nil }

        var profile = Profile()
        // « 99 % » : on ne garde que les chiffres (l'espace varie selon la langue).
        if let text = info["sppower_battery_health_maximum_capacity"] as? String {
            profile.maximumCapacity = Int(text.filter(\.isNumber))
        }
        profile.cycleCount = info["sppower_battery_cycle_count"] as? Int
        switch info["sppower_battery_health"] as? String {
        case "Good", "Normal":
            profile.condition = .normal
        case "Service Recommended", "Check Battery", "Poor", "Replace Soon", "Replace Now":
            profile.condition = .serviceRecommended
        default:
            // Valeur inconnue : on ne devine pas, l'usure en % reste affichée.
            profile.condition = nil
        }
        return profile
    }
}
