import SwiftUI
import OtterScreenKit

/// Page « Fonctionnalités » : ce que l'île affiche, et dans quel ordre.
/// Onglets (visibles, ordre), éléments de l'accueil, options de l'onglet
/// Musique, bulle de volume, loutre…
struct FeaturesSettingsView: View {
    @EnvironmentObject var settings: OtterSettings
    @ObservedObject private var otterScreen = OtterScreenController.shared

    var body: some View {
        Form {
            Section {
                ForEach(Array(settings.orderedTabs.enumerated()), id: \.element) { index, tab in
                    tabRow(tab, index: index, count: settings.orderedTabs.count)
                }
            } header: {
                Text("Onglets de l'île")
            } footer: {
                caption("Décoche un onglet pour le retirer de la barre ; les flèches le déplacent. Le presse-papier (⌥V) et l'étagère (fichier glissé sur l'encoche) restent accessibles même masqués. L'onglet Assistants IA n'apparaît que si un assistant est suivi, l'onglet Raccourcis que s'il est activé (Réglages › Raccourcis et barre). Les onglets Développeur et OtterScreen sont décochés au départ. S'il y a plus d'onglets que de place, une flèche › affiche la suite.")
            }

            Section {
                ForEach(HomeItem.allCases) { item in
                    Toggle(isOn: homeBinding(item)) {
                        Label(item.title, systemImage: item.icon)
                    }
                }
                Toggle(isOn: $settings.showBattery) {
                    Label("Batterie", systemImage: "battery.75percent")
                }
            } header: {
                Text("Accueil")
            } footer: {
                caption("Ce qui s'affiche sur l'onglet Accueil. Un module retiré laisse sa place aux autres.")
            }

            Section {
                Picker("Terminal", selection: $settings.developerTerminal) {
                    ForEach(DevTerminal.installed) { terminal in
                        Text(terminal.name).tag(terminal.bundleID)
                    }
                }
                ForEach(settings.developerProjectFolders, id: \.self) { folder in
                    HStack {
                        Label((folder as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            settings.developerProjectFolders.removeAll { $0 == folder }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Ne plus chercher de projets dans ce dossier")
                    }
                }
                Button("Ajouter un dossier de projets…") { addProjectFolder() }
            } header: {
                Text("Onglet Développeur")
            } footer: {
                caption("Coche l'onglet Développeur ci-dessus pour l'afficher : bascule entre tes comptes GitHub (ceux de gh), projets récents, hôtes SSH, serveurs locaux et versions des outils. Les projets sont cherchés là où Claude Code a tourné et dans ~/Developer, ~/Projects, ~/Code… : ajoute ici les dossiers où tu ranges les tiens. Le terminal choisi s'ouvre dans le dossier d'un projet. Tout est lu sur ton Mac à l'affichage de l'onglet : aucun compte, jeton ni clé n'est enregistré ou envoyé.")
            }

            Section {
                Picker(selection: Binding(get: { otterScreen.fillsScreen }, set: { otterScreen.setFillsScreen($0) })) {
                    Text("Décor entier").tag(false)
                    Text("Remplir l'écran").tag(true)
                } label: {
                    Text("Cadrage")
                    Text(otterScreen.fillsScreen
                        ? "Le décor couvre tout l'écran : ses côtés sont rognés sur un écran moins large que lui."
                        : "Tout le décor reste visible : des marges à ses couleurs complètent un écran moins large que lui.")
                }
                Picker(selection: Binding(get: { otterScreen.shuffle }, set: { otterScreen.setShuffle($0) })) {
                    ForEach(OtterScreenController.Shuffle.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Changer de décor")
                    Text("Un décor tiré au hasard parmi ceux téléchargés. « À chaque déverrouillage » vaut aussi quand l'écran se rallume et au lancement d'OtterIsland.")
                }
                Toggle(isOn: Binding(get: { otterScreen.followsSun }, set: { _ in otterScreen.toggleSun() })) {
                    Text("Suivre le soleil")
                    Text(otterScreen.followsSun && !otterScreen.status.sunDetail.isEmpty
                        ? otterScreen.status.sunDetail
                        : "Le jour et la nuit du décor suivent le lever et le coucher du soleil, d'après la position approximative du Mac.")
                }
                ForEach(Schedule.allCases, id: \.self) { schedule in
                    Picker(schedule.title, selection: Binding(
                        get: { Int((schedule == .dawn ? otterScreen.dawn : otterScreen.dusk) * 2) },
                        set: { otterScreen.setHour(Double($0) / 2, for: schedule) }
                    )) {
                        ForEach(Array(schedule.choices), id: \.self) { halfHours in
                            Text(Schedule.range(halfHours)).tag(halfHours)
                        }
                    }
                    // Avec le soleil, ces horaires ne servent que de repli.
                    .disabled(otterScreen.status.hasPosition)
                }
            } header: {
                Text("Onglet OtterScreen")
            } footer: {
                caption(otterScreen.isReady
                    ? "Coche l'onglet OtterScreen ci-dessus pour l'afficher : fonds d'écran animés, téléchargés depuis le dépôt OtterScreen et mis à jour d'un clic. Sans le soleil, le décor passe au jour à l'aube et à la nuit au crépuscule choisis ici. La position n'est ni enregistrée ni envoyée."
                    : "Coche l'onglet OtterScreen ci-dessus, puis choisis un décor dans l'île : ces réglages s'activent dès qu'un décor est téléchargé.")
            }
            .disabled(!otterScreen.isReady)

            Section("Musique") {
                toggle("Bouton couper le son",
                       "Coupe ou rétablit le son du Mac en un clic, à gauche des commandes de lecture.",
                       isOn: $settings.musicShowMuteButton)
                toggle("Curseur de volume",
                       "Règle le volume du Mac depuis l'onglet, à côté du bouton couper le son.",
                       isOn: $settings.musicShowVolumeSlider)
                toggle("Bouton pour ouvrir l'app",
                       "Ouvre Spotify ou Musique depuis l'onglet ; quand rien ne joue, propose de les lancer.",
                       isOn: $settings.musicShowOpenApp)
                toggle("Suivi musique (la loutre nage)",
                       "Lit l'état de Spotify / Apple Music. macOS demandera l'autorisation Automatisation.",
                       isOn: $settings.musicFollow)
            }

            Section("Dans l'île") {
                toggle("Bulle de volume",
                       "Affiche le volume dans l'encoche quand il change. macOS affiche déjà la sienne : coupe celle-ci pour éviter le doublon.",
                       isOn: $settings.volumeHUDEnabled)
                toggle("Loutre de compagnie",
                       "Une petite loutre animée dans la rangée des onglets, qui réagit à ce qui se passe sur ton Mac.",
                       isOn: $settings.otterEnabled)
            }
        }
        .formStyle(.grouped)
    }

    private func tabRow(_ tab: NotchTab, index: Int, count: Int) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: tabBinding(tab)) {
                Label(tab.title, systemImage: tab.icon)
            }
            .toggleStyle(.checkbox)
            Spacer()
            Button { settings.moveTab(tab, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0)
                .help("Déplacer vers la gauche dans la barre")
            Button { settings.moveTab(tab, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index == count - 1)
                .help("Déplacer vers la droite dans la barre")
        }
        .buttonStyle(.borderless)
    }

    private func addProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Ajouter"
        panel.message = "Choisis un dossier qui contient tes projets, ou un projet."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !settings.developerProjectFolders.contains(url.path) {
            settings.developerProjectFolders.append(url.path)
        }
    }

    private func tabBinding(_ tab: NotchTab) -> Binding<Bool> {
        Binding(
            get: { settings.isTabVisible(tab) },
            set: { settings.setTab(tab, visible: $0) }
        )
    }

    private func homeBinding(_ item: HomeItem) -> Binding<Bool> {
        Binding(
            get: { settings.isHomeItemVisible(item) },
            set: { settings.setHomeItem(item, visible: $0) }
        )
    }

    private func toggle(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(detail)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
