import SwiftUI

/// Ce que la pastille flottante montre à côté de la loutre quand l'île est
/// repliée sur un écran sans encoche. Une seule activité à la fois, la plus
/// utile d'abord : un minuteur lancé exprès passe devant l'ambiance musicale.
///
/// Sur une vraie encoche il n'y a rien de tout ça : repliée, l'île y est
/// cachée derrière la découpe de l'écran.
enum IslandActivity: Equatable {
    /// Pomodoro en cours : le temps restant.
    case pomodoro
    /// Un morceau joue : trois barres qui dansent.
    case music

    /// Largeur ajoutée à la pastille (contenu + écart avec la loutre).
    var extraWidth: CGFloat {
        switch self {
        case .pomodoro: return 38
        case .music: return 19
        }
    }
}

/// Contenu de la pastille : la loutre, et l'activité en cours s'il y en a une.
///
/// Le verre est dessiné par l'appelant (`NotchGlassBackground` flottant) : la
/// pastille de l'île et celles des autres écrans partagent ainsi exactement la
/// même matière.
struct IslandPillContent: View {
    /// Hauteur de l'emplacement (la barre des menus).
    let height: CGFloat
    var activity: IslandActivity?
    /// Temps restant du Pomodoro, déjà formaté (« 24:13 »).
    var pomodoroText: String = ""
    /// Phase de pause : le minuteur passe au vert.
    var pomodoroIsRest = false
    /// Une demande d'assistant attend une réponse.
    var hasPending = false

    static func emojiSize(for height: CGFloat) -> CGFloat {
        min(13, max(10.5, (height - 2 * NotchMetrics.pillMargin) * 0.6))
    }

    var body: some View {
        HStack(spacing: 5) {
            Text("🦦")
                .font(.system(size: Self.emojiSize(for: height)))
                .overlay(alignment: .topTrailing) {
                    if hasPending {
                        Circle()
                            .fill(Otter.warning)
                            .frame(width: 5.5, height: 5.5)
                            .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 0.75))
                            .offset(x: 3, y: -1)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            switch activity {
            case .pomodoro:
                Text(pomodoroText)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(pomodoroIsRest ? Otter.positive : Otter.accent)
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            case .music:
                EqualizerBars()
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            case nil:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Trois barres qui battent : « ça joue ». Volontairement pas synchronisées sur
/// le son (il faudrait capturer l'audio) : c'est un témoin, pas un vumètre.
private struct EqualizerBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Hauteurs successives de chaque barre, en fraction de la hauteur totale.
    private static let pattern: [[CGFloat]] = [
        [0.45, 1.00, 0.60],
        [0.90, 0.50, 1.00],
        [0.55, 0.80, 0.40],
        [1.00, 0.40, 0.75],
    ]
    private static let barHeight: CGFloat = 10

    var body: some View {
        if reduceMotion {
            bars(Self.pattern[0])
        } else {
            TimelineView(.periodic(from: .now, by: 0.32)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / 0.32) % Self.pattern.count
                bars(Self.pattern[step])
                    .animation(.easeInOut(duration: 0.3), value: step)
            }
        }
    }

    private func bars(_ levels: [CGFloat]) -> some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill(Otter.accent)
                    .frame(width: 2.5, height: max(3, Self.barHeight * levels[index]))
            }
        }
        .frame(width: 12, height: Self.barHeight)
    }
}
