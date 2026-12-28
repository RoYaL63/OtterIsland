import AppKit
import Combine
import UserNotifications

/// Une ligne du Pense-bête : une chose à ne pas oublier, avec un réveil
/// facultatif.
struct Memo: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    /// Heure du réveil. `nil` : simple note, rien ne sonne.
    var alarm: Date?
    var done = false
    /// Le réveil a déjà sonné : on ne le rejoue pas au relancement.
    var rang = false
    /// Rendez-vous de l'agenda auquel ce réveil est lié (voir
    /// `AgendaEvent.alarmKey`). `nil` pour une note écrite à la main.
    var eventKey: String?

    /// Réveil encore à venir (ni sonné, ni coché).
    var hasPendingAlarm: Bool { alarm != nil && !rang && !done }
}

/// Pense-bête : notes à cocher, gardées sur le Mac (`memos.json`), et réveil
/// qui sonne à l'heure choisie. Module repris du fork Bento, de ProjetsElodie.
///
/// Les réveils sont vérifiés toutes les 15 s plutôt que programmés un par un :
/// un minuteur unique survit sans souci à la mise en veille du Mac, et un
/// réveil manqué pendant la veille sonne dès le retour.
@MainActor
final class MemoStore: ObservableObject {
    @Published private(set) var memos: [Memo] = []
    /// Note en cours de saisie. Gardée ici, pas dans la vue : l'île se replie
    /// dès que le pointeur la quitte, et la phrase à moitié écrite doit être
    /// encore là quand on la rouvre. Pas enregistrée sur le disque.
    @Published var draft = ""

    /// Appelé quand un réveil sonne (réaction de la loutre, ouverture de l'île).
    var onAlarm: ((Memo) -> Void)?

    private let fileName = "memos.json"
    private var timer: Timer?
    private let notifications = MemoNotifications()

    init() {
        memos = Persistence.load([Memo].self, from: fileName) ?? []
        // Réveils passés pendant qu'OtterIsland était fermée : on ne les fait pas
        // tous sonner d'un coup au démarrage, on les marque juste comme passés.
        let now = Date()
        for index in memos.indices where memos[index].hasPendingAlarm {
            if let alarm = memos[index].alarm, alarm < now.addingTimeInterval(-60) {
                memos[index].rang = true
            }
        }
        persist()
        updateTimer()
    }

    // MARK: Édition

    func add(_ text: String, alarm: Date?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        memos.insert(Memo(text: trimmed, alarm: alarm), at: 0)
        if alarm != nil { notifications.requestAuthorization() }
        changed()
    }

    func toggleDone(_ memo: Memo) {
        guard let index = memos.firstIndex(where: { $0.id == memo.id }) else { return }
        memos[index].done.toggle()
        changed()
    }

    func remove(_ memo: Memo) {
        memos.removeAll { $0.id == memo.id }
        changed()
    }

    func clearDone() {
        memos.removeAll(where: \.done)
        changed()
    }

    var hasDone: Bool { memos.contains(where: \.done) }

    // MARK: Réveils de rendez-vous

    /// Réveil déjà réglé pour ce rendez-vous, s'il y en a un.
    func alarm(for event: AgendaEvent) -> Memo? {
        memos.first { $0.eventKey == event.alarmKey && !$0.done }
    }

    /// Règle (ou remplace) le réveil d'un rendez-vous, `minutesBefore` avant
    /// son début. Rien si cette heure est déjà passée.
    func setAlarm(for event: AgendaEvent, minutesBefore: Int) {
        let date = event.start.addingTimeInterval(TimeInterval(-minutesBefore * 60))
        guard date > Date() else { return }
        memos.removeAll { $0.eventKey == event.alarmKey }
        let time = event.start.formatted(date: .omitted, time: .shortened)
        var memo = Memo(text: "\(event.title) à \(time)", alarm: date)
        memo.eventKey = event.alarmKey
        memos.insert(memo, at: 0)
        notifications.requestAuthorization()
        changed()
    }

    func removeAlarm(for event: AgendaEvent) {
        memos.removeAll { $0.eventKey == event.alarmKey }
        changed()
    }

    /// Prochaine occurrence de l'heure choisie : aujourd'hui si elle n'est pas
    /// encore passée, sinon demain.
    static func nextOccurrence(of time: Date, after now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.nextDate(
            after: now,
            matching: parts,
            matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(60)
    }

    // MARK: Réveil

    private func changed() {
        persist()
        updateTimer()
    }

    /// Le minuteur ne tourne que s'il reste un réveil à venir.
    private func updateTimer() {
        let needed = memos.contains(where: \.hasPendingAlarm)
        if needed, timer == nil {
            let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkAlarms() }
            }
            timer.tolerance = 2
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            checkAlarms()
        } else if !needed {
            timer?.invalidate()
            timer = nil
        }
    }

    private func checkAlarms() {
        let now = Date()
        var fired: [Memo] = []
        for index in memos.indices where memos[index].hasPendingAlarm {
            if let alarm = memos[index].alarm, alarm <= now {
                memos[index].rang = true
                fired.append(memos[index])
            }
        }
        guard !fired.isEmpty else { return }
        changed()
        ring()
        for memo in fired {
            notifications.post(memo)
            onAlarm?(memo)
        }
    }

    /// Trois tintements : assez pour l'entendre, sans devenir pénible.
    private func ring() {
        for delay in [0.0, 1.1, 2.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                NSSound(named: "Glass")?.play()
            }
        }
    }

    private func persist() {
        Persistence.save(memos, to: fileName)
    }
}

/// Notifications du Pense-bête. La permission n'est demandée qu'au premier
/// réveil réglé : une simple note n'en a pas besoin. Sans elle, le réveil
/// sonne quand même et l'île s'ouvre ; seule la bannière manque.
@MainActor
private final class MemoNotifications {
    private var asked = false

    func requestAuthorization() {
        guard !asked else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(_ memo: Memo) {
        let content = UNMutableNotificationContent()
        content.title = "Pense-bête"
        content.body = memo.text
        // Le son vient déjà d'OtterIsland : pas de second tintement par-dessus.
        let request = UNNotificationRequest(identifier: memo.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}
