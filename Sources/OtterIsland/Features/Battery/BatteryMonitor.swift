import Foundation
import IOKit.ps

/// Lit l'état de la batterie via IOKit et se met à jour quand la source d'alimentation change.
@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var percentage: Int = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isPluggedIn = false
    /// Minutes restantes (décharge) ou jusqu'à pleine charge. nil si en calcul.
    @Published private(set) var minutesRemaining: Int?
    /// Usure, cycles, état et chargeur. nil tant que la première lecture n'est
    /// pas faite, ou sur un Mac sans batterie (voir `hasBattery`).
    @Published private(set) var health: BatteryHealth?
    /// false sur un Mac de bureau, une fois la première lecture faite.
    @Published private(set) var hasBattery = true

    private var isReadingHealth = false

    private var runLoopSource: CFRunLoopSource?

    init() {
        refresh()
        startObserving()
        refreshHealth()
    }

    /// Relit la santé de la batterie en arrière-plan : `system_profiler` prend
    /// une fraction de seconde, l'île ne doit jamais l'attendre.
    func refreshHealth() {
        guard !isReadingHealth else { return }
        isReadingHealth = true
        Task {
            let health = await Task.detached(priority: .utility) { BatteryHealth.read() }.value
            self.health = health
            self.hasBattery = health != nil
            self.isReadingHealth = false
        }
    }

    private func startObserving() {
        // Le callback C reçoit un pointeur vers self pour repasser sur le main actor.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in monitor.refresh() }
        }, context)?.takeRetainedValue() else { return }

        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue()
                    as? [String: Any] else { continue }

            if let current = desc[kIOPSCurrentCapacityKey] as? Int,
               let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
                percentage = Int((Double(current) / Double(max)) * 100.0)
            }
            if let state = desc[kIOPSPowerSourceStateKey] as? String {
                let plugged = (state == kIOPSACPowerValue)
                // Chargeur branché ou retiré : la ligne « chargeur » change.
                if plugged != isPluggedIn {
                    isPluggedIn = plugged
                    refreshHealth()
                }
            }
            if let charging = desc[kIOPSIsChargingKey] as? Bool {
                isCharging = charging
            }
            // -1 = macOS calcule encore l'estimation.
            let key = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            if let minutes = desc[key] as? Int {
                minutesRemaining = minutes >= 0 ? minutes : nil
            }
        }
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }
}
