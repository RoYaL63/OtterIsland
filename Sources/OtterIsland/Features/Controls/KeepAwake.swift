import Foundation
import IOKit.pwr_mgt

/// Anti-veille : empêche l'écran de s'éteindre et le Mac de s'endormir, le
/// temps d'une présentation, d'un téléchargement ou d'une lecture.
///
/// C'est une « assertion » d'alimentation, le mécanisme officiel (celui de
/// `caffeinate`) : rien n'est modifié dans les réglages d'énergie, et macOS la
/// lève tout seul si l'app se ferme. Elle n'empêche pas la veille quand on
/// rabat l'écran du MacBook.
@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var isActive = false
    /// Fin programmée, ou nil si l'anti-veille dure jusqu'à ce qu'on l'arrête.
    @Published private(set) var endDate: Date?

    private var assertion: IOPMAssertionID = IOPMAssertionID(0)
    private var timer: Timer?

    /// Durées proposées, en minutes.
    static let presets = [30, 60, 120]

    func toggle() {
        if isActive { stop() } else { start(minutes: nil) }
    }

    /// Active l'anti-veille pour `minutes`, ou sans limite si nil.
    func start(minutes: Int?) {
        stop()
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "OtterIsland : anti-veille" as CFString,
            &id
        )
        guard result == kIOReturnSuccess else { return }
        assertion = id
        isActive = true
        guard let minutes else { return }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        endDate = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        guard isActive else { return }
        IOPMAssertionRelease(assertion)
        assertion = IOPMAssertionID(0)
        isActive = false
    }

    /// « 42 min », « 1 h 05 » : ce qu'il reste, ou nil sans limite.
    var remainingText: String? {
        guard let endDate else { return nil }
        let minutes = max(1, Int((endDate.timeIntervalSinceNow / 60).rounded(.up)))
        return minutes >= 60 ? "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" : "\(minutes) min"
    }
}
