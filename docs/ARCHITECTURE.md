# Architecture

## Vue d'ensemble

```
OtterIslandApp (@main, SwiftUI App)
  └── AppDelegate (NSApplicationDelegate, agent app)
        ├── OtterSettings         (état persistant, ObservableObject)
        ├── NotchWindowController (crée et positionne le NSPanel)
        │     └── NotchWindow (NSPanel transparent, niveau statusBar)
        │           └── NSHostingView
        │                 └── NotchRootView (SwiftUI)
        │                       ├── forme de l'encoche (collapsed / expanded)
        │                       ├── OtterSceneView (SpriteView SpriteKit)
        │                       ├── BatteryBadge
        │                       └── ClaudeCodeCard
        └── Providers (injectés dans NotchViewModel)
              ├── BatteryMonitor      (IOKit)
              ├── NowPlayingProvider  (stub -> Milestone 2)
              └── ClaudeCodeInbox     (surveillance de dossier)
```

## Principes

1. **Un module par feature.** Chaque dossier sous `Features/` est autonome: un provider `ObservableObject` + sa vue. Le `NotchViewModel` agrège, il ne contient pas de logique métier.
2. **La fenêtre est bête.** `NotchWindow` ne fait que se placer et rester transparente. Toute l'UI est SwiftUI, testable en preview.
3. **Zéro dépendance externe au Milestone 1.** Pas de SPM tiers tant qu'on n'en a pas besoin. La loutre est générée en code pour éviter les assets binaires dans le dépôt au départ.
4. **Détection d'encoche robuste.** On lit `safeAreaInsets` et les zones auxiliaires. Fallback propre sur les écrans sans encoche (pastille flottante dans la barre des menus, voir plus bas).

## Cycle de vie de la fenêtre

- `applicationDidFinishLaunching` passe l'app en `.accessory` (pas de Dock).
- `NotchWindowController.showOnActiveScreen()` calcule `NotchMetrics` pour l'écran actif et pose le panneau.
- On observe `NSApplication.didChangeScreenParametersNotification` pour repositionner (changement de résolution, écran externe branché).

## État collapsed / expanded

`NotchViewModel.isExpanded` bascule au survol (`onHover`). La forme de l'encoche s'anime avec un `withAnimation(.spring)`. Collapsed = largeur de l'encoche réelle. Expanded = carte plus large et plus haute qui déborde sous l'encoche.

## Écran sans encoche : la pastille flottante

Sur un écran sans encoche, `NotchMetrics` ne trouve pas d'encoche et `NotchViewModel.isFloating` passe à vrai. La même fenêtre et la même vue servent alors une autre géométrie :

- **Repliée**, l'île est une capsule (`NotchShape.isFloating`) inscrite dans la barre des menus, à `NotchMetrics.pillMargin` du haut et du bas. `IslandPillContent` y dessine la 🦦, la pastille orange des demandes en attente et, s'il y en a une, l'`IslandActivity` (temps du Pomodoro, égaliseur de la musique) qui l'élargit.
- **Ouverte**, c'est une carte aux quatre coins arrondis, décollée du bord de `NotchViewModel.floatingTopInset`. `topChrome` remplace la hauteur d'encoche dans le calcul de la marge haute du contenu.
- `NotchViewModel.collapsedSize` / `collapsedRect` sont la **seule** source de la taille repliée : la vue, la zone de survol de `NotchWindowController` et la zone de molette de `GestureController` les lisent toutes les trois. Une activité qui élargit la pastille élargit donc aussi sa zone sensible.

En mode « tous les écrans », les écrans qui ne portent pas l'île affichent la même capsule via `IslandHandleView`.

## Luminosité des écrans

`DisplayBrightnessController` (`Features/Displays/`) expose un `DisplayLevel` par écran actif et choisit la méthode écran par écran :

| Méthode | Écrans | Comment |
|---|---|---|
| `.native` | Écran du Mac, écrans Apple | Framework privé `DisplayServices` (`DisplayServicesGetBrightness` / `SetBrightness`), résolu par `dlsym`. Relu toutes les 2 s tant que l'onglet est affiché, pour suivre les touches du clavier. |
| `.ddc` | Écrans externes sur Apple Silicon | DDC/CI sur I2C via `IOAVServiceReadI2C` / `WriteI2C` (`DDC.swift`), code VCP `0x10`. Chaque `DCPAVServiceProxy` externe du registre IOKit est rapproché d'un `CGDirectDisplayID` par fabricant, modèle, numéro de série et nom. |
| `.software` | Écran qui ne répond pas en DDC | Table gamma (`CGSetDisplayTransferByTable, à partir de la table d'origine mémorisée`) : assombrit l'image sans toucher au rétroéclairage, plancher à 12 %. |
| `.pending` | Pas encore sondé | Les réglages sont ignorés, pour ne pas assombrir en logiciel un écran qui sait faire du DDC. |

L'I2C est lent (une lecture prend quelques dizaines de millisecondes) : tout passe par une file série, et les écritures sont **fusionnées** — pendant un glisser du curseur, seule la dernière valeur en attente part. Ces symboles sont privés : chacun est résolu à l'exécution et son absence fait simplement retomber sur la méthode suivante. Sur Mac Intel, il n'y a pas d'`IOAVService` : les écrans externes passent en `.software`.

Les autres bascules de l'onglet Contrôles suivent le même principe d'un petit objet autonome : `KeepAwake` (assertion `IOPMAssertion`, visible dans `pmset -g assertions`), `MicrophoneMute` (CoreAudio, périphérique d'entrée par défaut), `SystemAppearance` (SkyLight, repli AppleScript).

## Icônes cachées de la barre des menus

`MenuBarManager` pose un point dans la barre quand macOS cache des icônes (mode « Quand la place manque », par défaut) ; un clic ouvre `MenuBarStripController`, un panneau non activant placé juste sous la barre, qui liste sur une ligne les icônes cachées.

- **Quand montrer le point** : sur macOS 27, macOS pose lui-même un chevron (`menu-bar-overflow-indicator`, chez `MenuBarAgent`) dès qu'une icône ne tient plus. Sa présence est relue à chaque changement d'app, d'écran, et toutes les 15 s : une seule app interrogée, quelques millisecondes. Avant macOS 27, c'est la lecture complète qui répond, aux changements d'app seulement. Le point ne s'efface que 10 s après la fin du débordement.
- **Place du point** : macOS cache d'abord les icônes les plus à gauche, et c'est là qu'il range une nouvelle venue. Le point est donc créé tout à droite (`NSStatusItem Preferred Position` écrit avant sa création), et sa place est gardée par l'app, macOS l'oubliant quand l'icône est retirée.

- **Lecture** (`MenuBarScanner`) : depuis macOS 26, les icônes ne sont plus des fenêtres énumérables par `CGWindowList` (un seul processus, `MenuBarAgent`, dessine la barre). On passe donc par l'Accessibilité : l'attribut `AXExtrasMenuBar` de chaque app en cours donne ses icônes et leur cadre. Celles du système sont enveloppées dans un groupe qu'il faut ouvrir pour atteindre le vrai `AXMenuBarItem`. Les apps sont interrogées en parallèle hors du fil principal, avec un délai court pour ne pas attendre une app figée (environ 0,3 s pour une centaine d'apps).
- **Icônes retirées (macOS 27)** : une icône qui ne tient plus disparaît de l'`AXExtrasMenuBar` de son app. Son emplacement reste lisible dans la fenêtre que `MenuBarAgent` tient pour chaque écran : un groupe par icône, les cachées empilées à gauche du chevron, dont l'enfant porte le PID de l'app. Pour en ouvrir une, on déplie le chevron (`AXPress`), on attend que l'app expose à nouveau l'icône, puis on appuie dessus. Limite de macOS : au-delà de ce que la barre dépliée peut montrer (une cinquantaine d'icônes sur un écran large), le reste n'est exposé nulle part.
- **Verdict** : une icône est dite cachée si son cadre est à gauche du chevron, hors de tout écran, commence avant le bord droit de l'encoche, ou chevauche les menus de l'app au premier plan. Les positions sont celles de l'écran dont la barre est active.
- **Clic** : `AXPress` sur l'élément, après avoir refermé la rangée. Repli sur un vrai clic pour les rares icônes sans action, si elles sont à l'écran.
- **Diagnostic** : clic droit sur le point › « Copier le diagnostic » met dans le presse-papier le relevé complet (cadre et verdict de chaque icône), à joindre à un signalement.

## Onglet Développeur

`DevHub` (`Features/Developer/`) agrège quatre lectures, toutes lancées hors du fil principal et seulement quand l'onglet est affiché :

| Source | Comment | Fichier |
|---|---|---|
| Profils GitHub | `gh auth status --json hosts` (jamais `--show-token`), bascule par `gh auth switch` | `GitHubProfiles.swift` |
| Projets | Dossier de travail (`cwd`) du dernier journal de chaque dossier de `~/.claude/projects`, plus les dépôts de `~/Developer`, `~/Projects`… et des dossiers ajoutés dans les réglages (`developerProjectFolders`). Branche et dépôt distant sont lus dans `.git` (`HEAD`, `config`), worktrees compris, sans lancer `git` | `DevProjects.swift` |
| Connexions | `lsof` pour les ports en écoute de l'utilisateur, filtrés (ni apps, ni système, ni ports éphémères ≥ 49 152), `proc_pidinfo` pour le dossier du processus ; `~/.ssh/config` (`Host`, `HostName`, `User`, `Include`) et `ps` pour les sessions ouvertes | `DevConnections.swift` |
| Outils | `--version` de chaque outil trouvé, en parallèle | `DevConnections.swift` |

Une app lancée depuis le Finder n'hérite pas du `PATH` du terminal : `DevShell` cherche les outils dans les dossiers d'installation usuels (Homebrew, `~/.local/bin`, nvm, volta, asdf, mise…) plutôt que d'exécuter le shell de l'utilisateur. Les relais de `/usr/bin` (git, python3, swift) ne sont lancés que si les outils de développement d'Apple sont installés, sans quoi macOS proposerait de les installer.

Rien de ce que l'onglet lit (comptes, projets, hôtes) n'est écrit dans les préférences ni dans le dépôt : tout est relu à l'affichage. Les aperçus de design et les images du site passent par `DevHub(previewProfiles:commitName:projects:)`, avec des comptes inventés, jamais ceux de la machine qui fait le rendu.

Une session SSH s'ouvre par une URL `ssh://alias` : le terminal par défaut la prend en charge, sans autorisation Automatisation.

## Onglet OtterScreen

Le moteur des fonds d'écran animés n'est pas dans ce dépôt : c'est le paquet Swift [OtterScreen](https://github.com/RoYaL63/OtterScreen) (`packages:` de `project.yml`), partagé avec l'app autonome.

```
dépôt OtterScreen
 ├─ OtterScreenCore   logique pure : soleil, modes, catalogue publié
 ├─ OtterScreenKit    moteur : ScreenEngine (fenêtres, lecture, pause), SceneLibrary (téléchargements)
 ├─ app OtterScreen   une icône de barre des menus posée sur le moteur
 └─ version « decors » catalog.json + une archive et une miniature par décor
                                   │
OtterIsland : OtterScreenController ──▶ OtterScreenPanel (onglet)
```

Deux circuits de mise à jour, volontairement séparés :

| Quoi | Comment ça arrive dans OtterIsland |
|---|---|
| Le code du moteur | `project.yml` suit la branche `main` du paquet : chaque build d'OtterIsland (donc chaque version) embarque le moteur du moment |
| Les décors | Jamais dans l'app. `SceneLibrary` lit `catalog.json` dans la version `decors` du dépôt ; chaque décor y porte une `revision` (empreinte de ses médias). Un décor installé garde la sienne dans `.revision` : une révision différente = mise à jour à signaler |

`OtterScreenController` (`Features/OtterScreen/`) relit le catalogue à l'ouverture de l'onglet, puis au lancement et quatre fois par jour dès qu'un décor est installé ; jamais sinon. Une archive est vérifiée (SHA-256 du catalogue) avant d'être dépliée, et seuls les sept fichiers attendus en sont extraits. Les décors vont dans `~/Library/Application Support/OtterScreen/Scenes/<id>/`.

**Un seul moteur à la fois.** L'île et l'app autonome embarquent le même moteur : sans règle, deux vidéos tourneraient l'une sur l'autre. `EngineHost` (dans le kit) tient donc un tour de rôle : un moteur qui démarre s'inscrit dans `~/Library/Application Support/OtterScreen/engine.plist` et l'annonce par une notification distribuée ; le moteur déjà en place s'arrête et prévient son hôte (`ScreenEngine.onDisplaced`). Le dernier lancé l'emporte, donc c'est toujours un geste de l'utilisateur qui décide. Côté île, `OtterScreenController` ne démarre jamais par-dessus un autre hôte : il affiche « Géré par l'app … » et attend « Gérer ici » ; déplacé, il éteint son interrupteur et le mémorise. Côté app autonome, une alerte au lancement demande qui gère le fond.

Les réglages du moteur sont rangés dans les préférences d'OtterIsland sous le préfixe `otterScreen` (`otterScreenWallpaper`, `otterScreenWallpaperMode`, `otterScreenSolar`, `otterScreenFillScreen`…). Le suivi du soleil est éteint au départ : il demande la position, donc une autorisation.

Le décor au hasard, lui, n'est pas dans le moteur : `OtterScreenController` écoute le déverrouillage (`com.apple.screenIsUnlocked`), le réveil des écrans et le changement de jour, puis appelle `ScreenEngine.select` sur un décor installé (`otterScreenShuffle`, `otterScreenShuffleDay`). L'app autonome n'a donc pas ce réglage.

Pour essayer des décors avant de les publier, lancer l'app avec `OTTERSCREEN_CATALOG_URL` pointant sur un `catalog.json` local (`file://…/build/decors/catalog.json`, fabriqué par `scripts/publish.py` du dépôt OtterScreen).

Sans Xcode, le paquet se compile à part : `swiftc -emit-module -emit-library -static` sur `Sources/OtterScreenCore` puis `Sources/OtterScreenKit`, et l'app avec `-I`/`-L` vers le résultat.

## Concurrence

Providers annotés pour tourner sur le main actor côté UI. Les sources IOKit / FSEvents postent sur des callbacks C: on repasse sur `DispatchQueue.main` avant de toucher un `@Published`.

## Conventions de code

- Swift API design guidelines. Noms explicites, pas d'abréviations.
- Une vue SwiftUI par fichier quand elle dépasse ~40 lignes.
- Les providers exposent des `@Published` simples, pas de Combine complexe tant que ce n'est pas nécessaire.
- Commentaires en français, courts, sur le pourquoi pas le quoi.
