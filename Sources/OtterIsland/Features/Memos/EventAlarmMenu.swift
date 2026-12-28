import SwiftUI
import AppKit

/// La cloche au bout d'un rendez-vous ouvre ce petit menu : régler un réveil
/// avant (15 min proposé en premier) ou le retirer. Le réveil rejoint le
/// Pense-bête, où il se voit et se supprime comme une note.
///
/// Repris du fork Bento (ProjetsElodie), où c'est le rendez-vous entier qui
/// ouvre le menu. Ici le clic sur la ligne garde son rôle — rejoindre la
/// visio — et le réveil a son propre bouton.
struct EventAlarmMenu<Label: View>: View {
    let event: AgendaEvent
    @ObservedObject var store: MemoStore
    @ViewBuilder var label: Label

    /// Délai proposé en premier.
    static var defaultMinutes: Int { 15 }
    private let otherChoices = [5, 30, 60]

    var body: some View {
        Menu {
            choice(Self.defaultMinutes, title: "Me prévenir 15 min avant")
            Menu("Autre délai") {
                ForEach(otherChoices, id: \.self) { minutes in
                    choice(minutes, title: Self.delayText(minutes) + " avant")
                }
                choice(0, title: "À l'heure du rendez-vous")
            }
            if let current = store.alarm(for: event), let alarm = current.alarm {
                Divider()
                Button("Retirer le réveil de \(alarm.formatted(date: .omitted, time: .shortened))") {
                    store.removeAlarm(for: event)
                }
            }
        } label: {
            label.contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(store.alarm(for: event) == nil
              ? "Ajouter un réveil avant ce rendez-vous"
              : "Réveil réglé : cliquer pour le changer")
    }

    @ViewBuilder
    private func choice(_ minutes: Int, title: String) -> some View {
        let date = event.start.addingTimeInterval(TimeInterval(-minutes * 60))
        let isCurrent = store.alarm(for: event)?.alarm == date
        // Un Toggle, pas un Button avec Label : dans un menu macOS, c'est lui
        // qui affiche la coche ✓ du délai déjà choisi.
        Toggle(title, isOn: Binding(
            get: { isCurrent },
            set: { on in
                if on {
                    store.setAlarm(for: event, minutesBefore: minutes)
                } else {
                    store.removeAlarm(for: event)
                }
            }
        ))
        // Trop tard pour ce délai : l'heure du réveil est déjà passée.
        .disabled(date <= Date())
    }

    static func delayText(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h" : "\(minutes) min"
    }
}

/// Cloche au bout de la ligne d'un rendez-vous à venir : pleine et colorée
/// quand un réveil est réglé, discrète sinon. Elle ouvre `EventAlarmMenu`.
struct EventAlarmButton: View {
    let event: AgendaEvent
    @ObservedObject var store: MemoStore

    private var isSet: Bool { store.alarm(for: event)?.hasPendingAlarm == true }

    var body: some View {
        EventAlarmMenu(event: event, store: store) {
            Image(systemName: isSet ? "bell.fill" : "bell")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(isSet ? Otter.accent : Otter.textTertiary)
                .frame(width: 14, height: 14)
        }
        .fixedSize()
    }
}
