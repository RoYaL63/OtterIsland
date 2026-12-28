import SwiftUI
import AppKit

/// Onglet Pense-bête : une ligne de saisie, un réveil facultatif, la liste à
/// cocher. Tout reste sur le Mac. Repris du fork Bento, de ProjetsElodie.
///
/// L'île ne prend le clavier que dans cet onglet (voir `KeyboardLease` et
/// `NotchWindow.allowsKey`) : ailleurs, ⌥V doit coller dans l'app active.
struct MemosPanel: View {
    @ObservedObject var store: MemoStore

    @State private var withAlarm = false
    @State private var alarmTime = Date().addingTimeInterval(3600)
    @State private var hovered: UUID?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            inputRow
            if store.memos.isEmpty {
                OtterEmptyState(
                    icon: "checklist",
                    title: "Rien à retenir pour l'instant",
                    subtitle: "Écris une chose à faire. Ajoute une heure avec 🔔 pour qu'OtterIsland sonne."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                OtterTile(horizontalPadding: 5, verticalPadding: 5) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(store.memos) { memo in
                                row(memo)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if store.hasDone {
                    HStack {
                        OtterActionLink(title: "Effacer les terminés", icon: "trash", tint: Otter.textTertiary) {
                            store.clearDone()
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(KeyboardLease())
    }

    // MARK: Saisie

    private var inputRow: some View {
        HStack(spacing: 6) {
            TextField("", text: $store.draft)
                .textFieldStyle(.plain)
                .font(.otterBody)
                .foregroundStyle(Otter.textPrimary)
                .tint(Otter.accent)
                .focused($fieldFocused)
                .onSubmit(add)
                // L'invite du système suit le mode clair / sombre de macOS :
                // en mode clair elle sortait gris foncé sur le verre sombre de
                // l'île, illisible. On la dessine avec l'encre de l'île.
                .background(alignment: .leading) {
                    if store.draft.isEmpty {
                        Text("Ne pas oublier de…")
                            .font(.otterBody)
                            .foregroundStyle(Otter.textTertiary)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous)
                        .fill(Otter.tileFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous)
                                .stroke(fieldFocused ? Otter.accent.opacity(0.6) : Otter.chipStroke, lineWidth: 0.75)
                        )
                )

            Button {
                withAlarm.toggle()
            } label: {
                Image(systemName: withAlarm ? "bell.fill" : "bell")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(withAlarm ? Otter.accent : Otter.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(withAlarm ? Otter.tileFillActive : Otter.tileFill))
                    .contentShape(Circle())
            }
            .buttonStyle(OtterPressStyle(scale: 0.9))
            .help(withAlarm ? "Retirer le réveil" : "Ajouter un réveil : OtterIsland sonnera à l'heure choisie")

            if withAlarm {
                DatePicker("", selection: $alarmTime, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .font(.otterValue)
                    .fixedSize()
            }

            Button(action: add) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Otter.onAccent)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Otter.accent))
                    .contentShape(Circle())
            }
            .buttonStyle(OtterPressStyle(scale: 0.9))
            .disabled(store.draft.trimmingCharacters(in: .whitespaces).isEmpty)
            .opacity(store.draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1)
            .help("Ajouter (Entrée)")
        }
    }

    private func add() {
        let alarm = withAlarm ? MemoStore.nextOccurrence(of: alarmTime) : nil
        store.add(store.draft, alarm: alarm)
        store.draft = ""
        withAlarm = false
    }

    // MARK: Ligne

    private func row(_ memo: Memo) -> some View {
        HStack(spacing: 8) {
            Button { store.toggleDone(memo) } label: {
                Image(systemName: memo.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(memo.done ? Otter.positive : Otter.textTertiary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(memo.done ? "Marquer comme à faire" : "Marquer comme fait")

            Text(memo.text)
                .font(.otterBody)
                .foregroundStyle(memo.done ? Otter.textTertiary : Otter.textPrimary)
                .strikethrough(memo.done, color: Otter.textTertiary)
                .lineLimit(2)

            Spacer(minLength: 6)

            if let alarm = memo.alarm {
                alarmLabel(alarm, memo: memo)
            }

            Button { store.remove(memo) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Otter.textTertiary)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Otter.tileFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hovered == memo.id ? 1 : 0)
            .help("Supprimer")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: Otter.Radius.medium, style: .continuous)
                .fill(hovered == memo.id ? Otter.tileFillActive : .clear)
        )
        .onHover { hovering in
            if hovering { hovered = memo.id } else if hovered == memo.id { hovered = nil }
        }
        .animation(Otter.hoverMotion, value: hovered)
    }

    /// « 🔔 14:30 », « demain 08:00 » ; barré une fois sonné.
    private func alarmLabel(_ alarm: Date, memo: Memo) -> some View {
        let calendar = Calendar.current
        let time = alarm.formatted(date: .omitted, time: .shortened)
        let text: String
        if calendar.isDateInToday(alarm) {
            text = time
        } else if calendar.isDateInTomorrow(alarm) {
            text = "demain \(time)"
        } else {
            text = alarm.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        }
        let pending = memo.hasPendingAlarm
        return HStack(spacing: 3) {
            Image(systemName: pending ? "bell.fill" : "bell.slash")
                .font(.system(size: 8.5, weight: .semibold))
            Text(text).font(.otterMeta).monospacedDigit()
        }
        .foregroundStyle(pending ? Otter.accent : Otter.textTertiary)
        .fixedSize()
    }
}

/// Prête le clavier à l'île tant que le Pense-bête est affiché.
///
/// La fenêtre de l'île ne devient jamais key, pour ne pas voler la saisie à
/// l'app active. Ici il faut pouvoir écrire : la vue autorise la fenêtre à
/// prendre le clavier quand elle y entre (un clic dans le champ suffit alors),
/// et le rend quand elle en sort — changement d'onglet ou île repliée.
private struct KeyboardLease: NSViewRepresentable {
    func makeNSView(context: Context) -> LeaseView { LeaseView() }
    func updateNSView(_ nsView: LeaseView, context: Context) {}

    static func dismantleNSView(_ nsView: LeaseView, coordinator: ()) {
        nsView.host?.releaseKeyboard()
    }

    final class LeaseView: NSView {
        /// Gardée à part : au démontage, `window` est déjà nil.
        weak var host: NotchWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let notch = window as? NotchWindow else { return }
            host = notch
            notch.allowsKey = true
        }
    }
}
