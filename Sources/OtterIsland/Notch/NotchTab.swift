import Foundation

/// Onglets de la carte étendue.
/// Ordre = priorité d'usage : presse-papier et captures juste après l'accueil
/// (ce sont les onglets les plus utilisés), miroir en dernier (accessible aussi
/// par la petite icône de l'accueil).
///
/// L'onglet d'accueil s'appelait « Loutre » et portait une patte : il était
/// nommé d'après sa décoration, pas d'après son contenu. Il regroupe les
/// indicateurs, le calendrier et le lecteur — c'est un accueil.
enum NotchTab: String, CaseIterable, Identifiable {
    case home
    /// Juste après l'accueil : luminosité des écrans, volume, bascules.
    case controls
    case clipboard
    case screenshots
    case monitor
    case music
    case agenda
    case memos
    case shelf
    case mirror
    /// Masqué par défaut : fonds d'écran animés (moteur du paquet OtterScreen).
    case otterScreen
    /// Masqué par défaut : profils GitHub, projets, connexions, outils.
    case developer
    case shortcuts
    case ai

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .controls: return "slider.horizontal.3"
        case .monitor: return "gauge.with.dots.needle.50percent"
        case .music: return "music.note"
        case .agenda: return "calendar"
        case .memos: return "checklist"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard"
        case .mirror: return "camera.fill"
        case .otterScreen: return "water.waves"
        case .screenshots: return "camera.viewfinder"
        case .ai: return "brain"
        case .shortcuts: return "bolt.fill"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var title: String {
        switch self {
        case .home: return "Accueil"
        case .controls: return "Contrôles"
        case .monitor: return "Moniteur"
        case .music: return "Musique"
        case .agenda: return "Agenda"
        case .memos: return "Pense-bête"
        case .shelf: return "Étagère"
        case .clipboard: return "Presse-papier"
        case .mirror: return "Miroir"
        case .otterScreen: return "OtterScreen"
        case .screenshots: return "Captures"
        case .ai: return "Assistants IA"
        case .shortcuts: return "Raccourcis"
        case .developer: return "Développeur"
        }
    }
}

/// Éléments de l'accueil qu'on peut afficher ou masquer
/// (Réglages › Fonctionnalités). La batterie garde son réglage historique,
/// `showBattery`.
enum HomeItem: String, CaseIterable, Identifiable {
    case memory, nextEvent, pomodoro, calendar, music, shortcuts, cleanup, mirror

    var id: String { rawValue }

    var title: String {
        switch self {
        case .memory: return "Mémoire (RAM)"
        case .nextEvent: return "Prochain rendez-vous"
        case .pomodoro: return "Pomodoro"
        case .calendar: return "Mini calendrier"
        case .music: return "Lecture en cours"
        case .shortcuts: return "Raccourcis"
        case .cleanup: return "Bouton Nettoyage du clavier"
        case .mirror: return "Bouton Miroir (si l'onglet Miroir est masqué)"
        }
    }

    var icon: String {
        switch self {
        case .memory: return "memorychip"
        case .nextEvent: return "calendar.badge.clock"
        case .pomodoro: return "timer"
        case .calendar: return "calendar"
        case .music: return "music.note"
        case .shortcuts: return "bolt.fill"
        case .cleanup: return "keyboard"
        case .mirror: return "camera.fill"
        }
    }
}
