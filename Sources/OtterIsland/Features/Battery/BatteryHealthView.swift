import SwiftUI

// MARK: - Batterie

/// Onglet Batterie de la fenêtre Moniteur : la charge du moment, puis ce qui
/// compte dans la durée — l'usure, les cycles, l'état — avec de quoi les lire.
struct MonitorBatteryView: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                charge
                if let health = battery.health {
                    wear(health)
                    adapter(health)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .onAppear { battery.refreshHealth() }
    }

    // MARK: Charge

    private var charge: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonitorStyle.sectionTitle("Charge")
            HStack(alignment: .top, spacing: 24) {
                gauge("Niveau", "\(battery.percentage) %", detail: chargeState)
                if let minutes = battery.minutesRemaining, minutes > 0 {
                    gauge(battery.isCharging ? "Pleine dans" : "Autonomie", duration(minutes),
                          detail: battery.isCharging
                              ? "Estimation de macOS au rythme de charge actuel."
                              : "Estimation de macOS selon ce que fait le Mac en ce moment.")
                }
            }
        }
    }

    private var chargeState: String {
        if battery.isCharging { return "En charge." }
        if battery.isPluggedIn {
            return "Branché, sans charger : batterie pleine, ou macOS retarde la fin de charge pour la ménager."
        }
        return "Sur batterie."
    }

    // MARK: Usure

    private func wear(_ health: BatteryHealth) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            MonitorStyle.sectionTitle("Santé")
            HStack(alignment: .top, spacing: 24) {
                if let percent = health.maximumCapacityPercent {
                    gauge("Capacité maximale", "\(percent) %",
                          detail: "Ce que la batterie stocke encore par rapport à neuve. Sous \(BatteryHealth.wornThreshold) %, l'autonomie baisse nettement.",
                          tint: percent < BatteryHealth.wornThreshold ? .orange : .primary)
                }
                if let cycles = health.cycleCount {
                    gauge("Cycles", "\(cycles)",
                          detail: "Un cycle = 100 % de charge consommés, en une ou plusieurs fois. Les batteries des MacBook récents sont prévues pour 1 000 cycles.")
                }
                gauge("État", health.condition.label,
                      detail: health.condition == .serviceRecommended
                          ? "macOS conseille de faire vérifier la batterie : elle tient moins la charge qu'à l'origine."
                          : "État déclaré par macOS, le même que dans Réglages Système › Batterie.",
                      tint: health.condition == .serviceRecommended ? .orange : .primary)
            }
            if let design = health.designCapacity, let nominal = health.nominalCapacity {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: min(Double(nominal), Double(design)), total: Double(design))
                        .tint(health.isWorn ? .orange : .accentColor)
                    Text("\(nominal) mAh aujourd'hui sur \(design) mAh à l'origine")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 420, alignment: .leading)
            }
        }
    }

    // MARK: Chargeur

    @ViewBuilder
    private func adapter(_ health: BatteryHealth) -> some View {
        if battery.isPluggedIn, health.adapterWatts != nil || health.adapterName != nil {
            VStack(alignment: .leading, spacing: 8) {
                MonitorStyle.sectionTitle("Chargeur")
                HStack(spacing: 8) {
                    Image(systemName: "powerplug").foregroundStyle(.secondary)
                    Text([health.adapterWatts.map { "\($0) W" }, health.adapterName]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.callout)
                }
                if let watts = health.adapterWatts, watts < 30 {
                    Text("Un chargeur de faible puissance recharge lentement, et peut ne pas suffire quand le Mac travaille dur.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: Outils

    private func gauge(_ label: String, _ value: String, detail: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(tint)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 190, alignment: .leading)
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" : "\(minutes) min"
    }
}
