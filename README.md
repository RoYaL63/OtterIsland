<div align="center">

<img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Icône OtterIsland">

# OtterIsland

**L'encoche de ton MacBook devient une île vivante** : presse-papier, captures, moniteur système,
mode présentateur, agenda, musique… et une petite loutre de compagnie.

[![Dernière version](https://img.shields.io/github/v/release/RoYaL63/OtterIsland?label=version&color=5EE9D3)](https://github.com/RoYaL63/OtterIsland/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

### [🌐 Découvrir et télécharger sur le site](https://royal63.github.io/OtterIsland/)

<sub>Les fonctions en images, les autorisations expliquées une à une, l'installation pas à pas : <a href="https://royal63.github.io/OtterIsland/"><b>royal63.github.io/OtterIsland</b></a></sub>

<sub>Gratuit et open source · macOS 14 ou plus récent · Mac à encoche ou non · <a href="https://github.com/RoYaL63/OtterIsland/releases/latest/download/OtterIsland.dmg">téléchargement direct du .dmg</a></sub>

<sub>macOS bloque le premier lancement ? C'est normal, l'app n'est pas notarisée : <a href="https://royal63.github.io/OtterIsland/#installer">le site explique comment la débloquer</a> en deux clics, sans Terminal ni mot de passe admin.</sub>

</div>

---

> ### 🍱 Coup de projecteur : [Bento](https://github.com/ProjetsElodie/Bento), par [@ProjetsElodie](https://github.com/ProjetsElodie)
>
> Un fork d'OtterIsland **sans encoche** : un panneau qui se déroule depuis la barre des menus, avec sa propre mascotte. Si l'île n'est pas ton truc, [va voir Bento](https://github.com/ProjetsElodie/Bento).
>
> Plusieurs fonctions d'OtterIsland viennent de ce fork : le **pense-bête et ses alarmes**, le **réveil avant un rendez-vous**, la **santé de la batterie**, le **suivi de Cowork** et le **lien de visio** retrouvé dans le lieu d'un évènement. Merci !

## Communauté et soutien

🦦 **Rejoignez-moi sur la [communauté Cube](https://ressources.cube.fr/l/j4nb7bn)** pour échanger ou co-construire des apps.

💛 **Soutenez-moi en utilisant mes liens de parrainage :**

- [Hostinger](https://hostinger.fr?REFERRALCODE=5QYMAILLEWXJ)
- [Lovable](https://lovable.dev/invite/265ZPB4)
- [Dreamflow](https://dreamflow.app/?grsf=augustin-0dlzrd)
- [Wispr Flow](https://wisprflow.ai/r?AUGUSTIN29)
- [Comet (Perplexity)](https://www.perplexity.ai/browser/invite-ga)
- [École Cube](https://ressources.cube.fr/l/myd27c7)
- [Proton](https://pr.tn/ref/6YCJEFG7)

---

## Sommaire

- [Installer](#installer)
- [Fonctionnalités](#fonctionnalités)
  - [L'île](#lîle) · [La loutre de compagnie](#la-loutre-de-compagnie) · [Contrôles](#contrôles--luminosité-de-chaque-écran-anti-veille-micro) · [Presse-papier](#presse-papier) · [Captures d'écran](#captures-décran) · [Moniteur](#moniteur)
  - [Live — mode présentateur](#live--mode-présentateur) · [Nettoyage du clavier](#nettoyage-du-clavier)
  - [Agenda, pense-bête, musique, étagère, miroir, Pomodoro](#agenda-pense-bête-musique-étagère-miroir-pomodoro) · [Raccourcis et barre des menus](#raccourcis-et-barre-des-menus) · [Assistants IA](#assistants-ia--claude-code-cowork-et-codex) · [Développeur](#développeur--profils-github-projets-connexions) · [OtterScreen](#otterscreen--fonds-décran-animés)
- [Autorisations macOS](#autorisations-macos)
- [Confidentialité : clés, comptes, données personnelles](#confidentialité--clés-comptes-données-personnelles)
- [Mettre à jour · désinstaller](#mettre-à-jour--désinstaller)
- [Compiler, forker, contribuer](#compiler-forker-contribuer)
- [Forks de la communauté](#forks-de-la-communauté)
- [Communauté et soutien](#communauté-et-soutien)

---

## Installer

> 💡 Cette page est la version technique. **Le [site](https://royal63.github.io/OtterIsland/)** présente l'app avec des images et guide l'installation pas à pas.

1. **Télécharger** : récupérez [OtterIsland.dmg](https://github.com/RoYaL63/OtterIsland/releases/latest/download/OtterIsland.dmg), ouvrez-le et glissez la loutre sur le dossier **Applications**.
2. **Lancer** : ouvrez OtterIsland depuis Applications. Si vous la lancez depuis ailleurs (Téléchargements, l'image disque), elle propose de s'installer toute seule dans Applications.
3. **Débloquer l'app, une seule fois** : elle n'est pas notarisée par Apple, donc macOS affiche « Élément "OtterIsland" non ouvert ».
   - Cliquez sur **Terminé** (surtout pas *Placer dans la corbeille*).
   - Allez dans **Réglages Système › Confidentialité et sécurité** et descendez jusqu'à la section *Sécurité*.
   - À côté de « L'ouverture de "OtterIsland" a été bloquée », cliquez sur **Ouvrir quand même**, validez avec Touch ID ou votre mot de passe, puis cliquez sur **Ouvrir**.
   - Pour les adeptes du Terminal, une ligne suffit : `xattr -dr com.apple.quarantine /Applications/OtterIsland.app`
4. **C'est parti** : la loutre vit dans l'encoche et dans la barre des menus (🦦), sans icône dans le Dock. Survolez l'encoche pour ouvrir l'île.
5. **Autorisations, au fil de l'eau** : l'app ne demande un accès que quand une fonction en a besoin, et tous sont facultatifs. Ils se règlent dans Réglages Système › Confidentialité et sécurité :
   - **Accessibilité** : coller depuis l'historique du presse-papier, masquer les clés pendant le Live, afficher les touches.
   - **Surveillance des saisies** : verrouiller le clavier pour le nettoyer.
   - **Calendriers / Rappels** : agenda et prochain rendez-vous.
   - **Caméra** : le miroir.
   - **Automatisation** : piloter Spotify ou Musique.
   - **Position** (approximative) : seulement si tu demandes aux fonds d'écran de suivre le vrai lever du soleil.
   - Rien d'autre : pas d'enregistrement de l'écran, pas de micro.
6. **Mises à jour** : Réglages de l'app › Mise à jour › **Installer et redémarrer**. Le déblocage de l'étape 3 n'est plus à refaire.

### En option : OtterScreen, à part

Les fonds d'écran animés sont **déjà dans OtterIsland** : coche l'onglet OtterScreen dans **Réglages › Fonctionnalités**, il n'y a rien d'autre à installer ([détails](#otterscreen--fonds-décran-animés)).

Si tu ne veux que les fonds d'écran, sans l'île, [OtterScreen](https://github.com/RoYaL63/OtterScreen) est une petite app de barre des menus qui s'installe séparément. Les deux peuvent cohabiter : une seule affiche le fond à la fois, et tu choisis laquelle.

Le code est sous licence MIT : forks, idées et retours bienvenus, ici ou dans les [issues GitHub](https://github.com/RoYaL63/OtterIsland/issues). Je suis preneur de tous vos retours, surtout sur le mode Live si vous faites des démos ou des formations.

---

## Fonctionnalités

### L'île

- **Au survol**, l'encoche s'ouvre en carte : accueil (batterie, mémoire, prochain rendez-vous, Pomodoro), contrôles, presse-papier, captures, moniteur, musique, agenda, pense-bête, étagère, miroir.
- **Pas d'ouverture intempestive** : il faut que le pointeur s'**arrête** sur l'encoche (délai réglable). Traverser la zone pour cliquer un onglet de navigateur n'ouvre rien.
- **Molette** au-dessus de l'encoche pour ouvrir ou fermer.
- **HUD de volume** dans l'encoche (désactivable : macOS affiche déjà le sien).
- **Tout se règle** dans Réglages › Fonctionnalités : onglets affichés et leur ordre, éléments de l'accueil (Pomodoro, RAM, calendrier…), options de l'onglet Musique.
- **Plusieurs écrans** : dans **Réglages › Encoche**, choisis où vit l'île — un écran fixe (celui du MacBook par défaut), l'écran sous le pointeur, ou tous les écrans. Sur un écran sans encoche (écran externe, Mac sans encoche), elle devient une **pastille 🦦 flottante** en verre au milieu de la barre des menus : survole-la ou clique-la, elle se déploie en une carte arrondie sur ses quatre coins, détachée du bord de l'écran. Repliée, la pastille s'élargit pour montrer le **temps du Pomodoro** en cours ou un petit égaliseur quand de la **musique** joue (désactivable dans Réglages › Encoche). Elle s'efface tant qu'une app est en plein écran sur cet écran (film, présentation, jeu), sauf pendant un Live.
- **Loutre de compagnie** en option : voir [ci-dessous](#la-loutre-de-compagnie).
- Design Liquid Glass, réglages fins de taille et de position par écran. **Apparence** (Réglages › Apparence) : style OtterIsland, style **Système** qui suit le mode clair / sombre, le Liquid Glass transparent / teinté et la couleur du thème de macOS, ou Personnalisé : couleur d'accentuation (dont celle du système), teinte et opacité du verre, Liquid Glass / verre dépoli / opaque, contraste du texte — avec aperçu en direct.

### La loutre de compagnie

Une petite loutre en pixel-art qui réagit à ce qui se passe sur ton Mac. **Désactivée par défaut** : active-la dans **Réglages › Général › Loutre de compagnie** (menu 🦦 de la barre des menus).

Une fois activée, elle se loge en version compacte dans la rangée des onglets de l'île, à gauche du bouton Live, sans prendre de place au contenu. Son animation suit ton contexte :

| Elle… | Quand… |
|---|---|
| joue | tu ouvres l'île |
| nage | de la musique joue (Spotify, Musique) |
| est contente | le Mac est en charge |
| met son casque | un Pomodoro est en cours |
| regarde l'heure | un rendez-vous commence dans moins de 5 min |
| est curieuse | Claude Code attend ta réponse |
| s'inquiète et se planque | la batterie est faible ou la mémoire sature |
| passe un chiffon | le clavier est verrouillé pour le nettoyage |
| s'endort, puis bâille sous la lune | tu es inactif, ou il fait nuit |

Et elle réagit sur le moment : coquillage lancé quand tu approuves une action Claude Code, flash à chaque capture d'écran, fichier attrapé au vol sur l'étagère, étirement de soulagement à la fin d'un Pomodoro. Elle s'efface pendant le Live.

### Contrôles : luminosité de chaque écran, anti-veille, micro

L'onglet **Contrôles** (curseurs) regroupe les réglages qu'on va d'habitude chercher dans le Centre de contrôle ou sur les boutons de l'écran :

- **Luminosité de chaque écran**, un curseur par écran : celui du Mac, et les **écrans externes** (deuxième, troisième…). Les écrans Apple sont pilotés par macOS ; les autres par **DDC/CI**, le protocole qui passe par le câble USB-C, Thunderbolt ou DisplayPort et que la plupart des moniteurs acceptent. Si un écran ne répond pas (certains adaptateurs HDMI, docks DisplayLink, DDC désactivé dans le menu du moniteur), OtterIsland **assombrit l'image** à la place : le rétroéclairage ne bouge pas, mais l'écran fatigue moins les yeux le soir.
- **Volume**, avec coupure du son d'un clic sur l'icône.
- **Anti-veille** : garde l'écran allumé le temps d'une présentation ou d'un long téléchargement. Clic droit pour une durée (30 min, 1 h, 2 h), sinon jusqu'à ce que tu la coupes.
- **Micro** : coupe ou rouvre le micro d'entrée pour toutes les apps d'un coup.
- **Apparence** : bascule clair / sombre.
- **Écrans** : éteint tous les écrans immédiatement, sans mettre le Mac en veille.

Aucune autorisation requise.

### Presse-papier

- **⌥V** (modifiable) depuis n'importe quel champ de texte : l'historique s'ouvre, un clic colle l'élément là où tu étais.
- Texte, images et captures d'écran ; 30 derniers éléments.
- **Les mots de passe copiés depuis un gestionnaire** (1Password, Bitwarden, Trousseau…) **ne sont jamais enregistrés.**

### Captures d'écran

- Après ⌘⇧4, une **notification cliquable** apparaît en bas à droite : un clic ouvre la capture dans **Aperçu** pour l'annoter, glisser la dépose ailleurs.
- La capture part **directement dans le presse-papier** : ⌘⇧4 puis ⌘V.
- Onglet **Captures** : la dernière en grand, les précédentes en bande.
- Un interrupteur coupe la vignette flottante de macOS, qui retarde la capture d'environ 5 secondes.

### Moniteur

- **Un verdict en une ligne** : « Tout va bien », « Redémarrage conseillé », « Fais de la place sur le disque »… et pour chaque constat, sa cause et l'action en un clic.
- **Mémoire détaillée** : apps, système, compressée, cache, libre, swap — avec ce que chaque part veut dire.
- **Chaleur** : température de la puce et ventilateurs (lus dans le SMC), charge sur 1/5/15 min, qui fait chauffer.
- **Applications** regroupées (les 30 processus de Chrome comptent comme une app), processus système expliqués (Spotlight qui indexe, iCloud qui synchronise…), quitter ou forcer l'arrêt.
- **Historique sur 14 jours** : les apps — et les pages web — qui ralentissent ton Mac **régulièrement**.
- **Batterie** : capacité maximale par rapport au neuf (en % et en mAh), nombre de cycles, état, chargeur branché et sa puissance — avec un avertissement « batterie usée » sous 80 %.
- **Rapport Markdown** exportable.

### Live — mode présentateur

Bouton **● Live** dans l'île, ou **⌃⌥L**. Le témoin ● apparaît sur la loutre de la barre des menus, et l'île devient une barre d'outils qui s'ouvre au survol.

| | |
|---|---|
| **Dessiner** | Stylo, flèche, rectangle, cercle, surligneur, laser. Les traits **s'estompent** après 3 à 20 s (ou restent). Une flèche ou un cercle tracés à main levée sont **redressés**. Maintenir **⌃** et glisser : trait rapide sans choisir d'outil. |
| **Pastilles numérotées** | Chaque clic pose ①, ②, ③… ; tape aussitôt une **étiquette** (↩ pour valider), ou reclique ailleurs pour la pastille seule. |
| **Curseur** | Anneau fin, **comète**, **étincelles** ou **pointillés** ; animation différente au clic gauche, au double-clic et au clic droit ; projecteur qui assombrit tout sauf autour du curseur. |
| **Touches affichées** | Les raccourcis tapés (⌘C, ⌘⇧4…) s'affichent en bas de l'écran — **jamais le texte tapé**. |
| **Masquage** | Les **champs mot de passe sont couverts dès qu'ils s'affichent** (le bouton œil reste visible), et les **clés API et mots de passe visibles** sont recouverts (OpenAI, Anthropic, Stripe, GitHub, AWS, Google, Slack, Airtable, Notion, jetons JWT, webhooks Make, en-têtes `Authorization: Bearer …`, `?key=` dans les URL…). Les apps sensibles (1Password, Trousseau, Messages…) sont cachées entières. |
| **Bureau caché** | Les icônes du bureau disparaissent derrière ton fond d'écran ; option pour masquer les autres apps. |
| **Concentration** | Coupe les notifications pendant le Live (via tes raccourcis Concentration). |
| **Personnaliser** | Palette et sélecteur de couleurs avec codes hexa, effets, tailles, apps à masquer, **raccourcis configurables**. |

> **Partage l'écran entier**, pas une seule fenêtre : sinon les participants ne voient ni les dessins ni les masques.
> Le Live ne capture **aucun** raccourci des apps (⌘Z, ⌘V, Échap continuent de marcher partout) et reste sous 2 % de processeur.

### Nettoyage du clavier

Un bouton de l'accueil **verrouille tout le clavier** le temps de le nettoyer : aucune touche ne déclenche quoi que ce soit. Un clic dans l'île le déverrouille — jamais une touche, puisqu'elles sont bloquées.

### Agenda, pense-bête, musique, étagère, miroir, Pomodoro

- **Agenda** : évènements des prochaines 24 h et rappels, à cocher depuis l'île. Le bouton **Rejoindre** trouve le lien de visio même quand il est rangé dans le champ « lieu » de l'évènement. Une **cloche** sur chaque évènement à venir programme une alarme (15 min avant par défaut, ou 5 min, 30 min, 1 h).
- **Pense-bête** : des notes courtes à cocher, tapées directement dans l'île, avec une alarme facultative. À l'heure dite, l'île s'ouvre sur le pense-bête, la loutre agite sa cloche et une notification part.
- **Musique** : titre, pochette, progression et contrôles pour **Spotify** et **Apple Music**, volume et coupure du son, bouton pour ouvrir le lecteur (ou le lancer quand rien ne joue).
- **Étagère** : glisse des fichiers sur l'encoche pour les garder sous la main, envoi **AirDrop**.
- **Miroir** : la caméra, pour vérifier sa tête avant une visio. Choix de la caméra (intégrée, USB, iPhone), image en miroir ou telle que les autres te verront, cadrage plein ou complet. **Fond et effets…** ouvre le miroir en grand avec les effets vidéo de macOS — arrière-plan, mode Portrait, Lumière studio, Cadre centré — pour te préparer.
- **Pomodoro** avec mode Concentration, pause de la musique et carillon.

### Raccourcis et barre des menus

- **Raccourcis** : épingle des apps, des dossiers ou fichiers, des liens et des raccourcis de l'app Raccourcis de macOS. Les trois premiers s'affichent en bas de l'accueil, une flèche › montre les autres ; un onglet dédié (éclair) est activable. À gérer dans **Réglages › Raccourcis et barre**.
- **Icônes cachées de la barre des menus** : quand une app a un long menu ou que l'encoche prend la place, macOS cache sans prévenir les icônes de droite qui ne tiennent plus. Un **point** apparaît alors tout à droite de la barre, et s'efface quand tout tient à nouveau : un clic dessus (ou depuis l'onglet Raccourcis) déroule toutes les icônes cachées **sur une ligne, juste sous la barre**, chacune représentée par l'icône de son app. Un clic sur l'une d'elles ouvre son menu ; le bouton ⋯ montre toutes les icônes. Dans **Réglages › Raccourcis et barre**, tu peux le garder toujours affiché ou le retirer. Demande l'autorisation Accessibilité.
- **Icône de la barre des menus** : par défaut l'emoji 🦦 rendu en verre (liseré fin, corps translucide), que macOS colore comme les icônes voisines. **Réglages › Apparence** propose d'autres icônes (empreinte, poisson, vagues, goutte, île) et trois rendus : verre, contour seul, ou couleur ; le point suit le même rendu.

### Assistants IA : Claude Code, Cowork et Codex

Dans **Réglages › Assistants IA**, choisis les assistants à suivre :

- **Statistiques** dans l'onglet **Assistants IA**, sur la journée, 7 jours ou 30 jours : **temps actif**, **conversations**, **tokens** et **temps par projet** (un dépôt git = un projet, les worktrees de Claude Code sont rattachés à leur dépôt), avec le détail jour par jour. Le temps actif compte les échanges séparés de moins de 5 minutes. Lu dans les journaux de session sur ce Mac (`~/.claude/projects`, `~/.codex/sessions`, et pour **Cowork** — à activer dans les réglages — les sessions de l'app Claude dans `~/Library/Application Support/Claude`), rien n'est envoyé nulle part. Les journaux ne sont relus **que quand tu ouvres l'onglet** (ou au clic sur ↻) : un premier relevé de 600 Mo prend moins de 2 secondes, les suivants ne lisent que ce qui a été ajouté.
- **Demandes** : « Claude veut utiliser Bash », « Claude attend ta réponse », « Codex a terminé » s'affichent dans le sous-menu **Demandes** de cet onglet, avec une pastille sur l'onglet et la loutre qui lève la tête, **sans jamais bloquer le reste de l'île**. Tu peux approuver, refuser, **ignorer** une demande périmée, ou tout ignorer ; elles disparaissent seules après une heure. Pour Claude Code, un clic sur **Brancher** ajoute le hook nécessaire (avec copie de sauvegarde de `~/.claude/settings.json`) ; pour Codex, une ligne à coller dans `~/.codex/config.toml`.

Le suivi de Codex est écrit d'après sa documentation, sans avoir pu l'essayer. L'app ChatGPT ne laisse rien de lisible sur le Mac : elle ne peut pas être suivie.

Pour tes propres scripts, l'**inbox par dossier** reste disponible : voir [docs/CLAUDE_CODE.md](docs/CLAUDE_CODE.md).

### Développeur : profils GitHub, projets, connexions

Un onglet pour celles et ceux qui codent, **décoché au départ** : active-le dans **Réglages › Fonctionnalités**.

- **Profil GitHub**, toujours en haut : une pastille par compte connecté à la ligne de commande de GitHub (`gh`), le compte actif en couleur. Un clic bascule (`gh auth switch`) : tes prochaines commandes `gh`, et tes `git push` en HTTPS si `gh` gère tes identifiants git, partent du bon compte. OtterIsland ne lit ni ne stocke aucun jeton : tout reste dans le trousseau, géré par `gh`.
- **Projets** : les dossiers où tu as lancé Claude Code, les dépôts de `~/Developer`, `~/Projects`, `~/Code`… et ceux des dossiers que tu ajoutes dans **Réglages › Fonctionnalités**, les plus récents d'abord. Un bouton ouvre un terminal dans le dossier (Terminal, iTerm, Warp, Ghostty… au choix dans les réglages), un autre la page du dépôt, un troisième ses demandes de fusion. Quand un dépôt appartient à un de tes comptes qui n'est **pas** le profil actif, la ligne le signale et bascule d'un clic — fini le push refusé parce qu'on était sur l'autre compte.
- **Connexions** : les **serveurs locaux** en écoute (ton `npm run dev`, un Django, une base de données), avec le dossier d'où ils tournent, un bouton pour les ouvrir dans le navigateur et un autre pour les arrêter (deux clics, pour éviter l'accident) ; et les **hôtes SSH** de `~/.ssh/config`, avec un voyant quand une session est ouverte et un bouton pour s'y connecter.
- **Outils** : les versions de git, gh, node, npm, pnpm, bun, deno, python, swift, go, cargo, docker et Homebrew installés.

Aucune autorisation requise. Seuls les noms d'hôtes et d'utilisateurs de `~/.ssh/config` sont lus, jamais les clés. Rien de ce que l'onglet affiche (comptes, projets, hôtes) n'est enregistré par OtterIsland ni envoyé où que ce soit : tout est relu sur ton Mac à chaque affichage.

### OtterScreen : fonds d'écran animés

[OtterScreen](https://github.com/RoYaL63/OtterScreen) anime le fond d'écran avec des décors qui passent du jour à la nuit. OtterIsland embarque son moteur : l'onglet **OtterScreen** (vagues), **décoché au départ**, le pilote depuis l'île, sans icône de plus dans la barre des menus. L'app OtterScreen reste disponible à part, pour qui ne veut que les fonds d'écran.

- **Décors** : un clic sur une vignette télécharge le décor (son poids est écrit dessus) puis l'affiche sur tous les écrans. Les décors ne sont pas dans l'app : ils viennent du dépôt OtterScreen et sont rangés dans `~/Library/Application Support/OtterScreen`. Clic droit : supprimer du Mac.
- **Mises à jour** : quand un décor a été refait, un **point orange** apparaît sur sa vignette et sur l'onglet, et « Mettre à jour » télécharge la nouvelle version. Les nouveaux décors publiés apparaissent tout seuls dans la liste, sans mettre OtterIsland à jour.
- **Animé ou Fixe**, **Auto, Jour ou Nuit** : en Auto, le décor fond du jour à la nuit à l'aube et au crépuscule (horaires dans **Réglages › Fonctionnalités**), ou avec le vrai lever et coucher du soleil si tu actives **Soleil**.
- **Entier ou Rempli** : Entier montre tout le décor, avec des marges à ses couleurs sur un écran moins large que lui (un portable à côté d'un écran ultra-large, par exemple) ; Rempli couvre tout l'écran, quitte à rogner les côtés du décor.
- **Décor au hasard** (bouton ⤨) : un autre décor, tiré parmi ceux que tu as téléchargés, **chaque jour** ou **à chaque déverrouillage** (et quand l'écran se rallume, ou au lancement d'OtterIsland). « Changer maintenant » en tire un tout de suite.
- **Sobre** : la vidéo se met en pause dès qu'aucun écran ne laisse voir le bureau, en veille et en mode économie d'énergie.

Rien n'est téléchargé, ni même demandé au réseau, tant que tu n'as pas ouvert l'onglet.

**Un seul gère le fond.** Si l'app OtterScreen est installée aussi, une seule des deux affiche le fond animé, pour ne pas faire tourner deux vidéos l'une sur l'autre :

- l'app OtterScreen l'affiche déjà : l'onglet indique « Géré par l'app OtterScreen » et l'île ne démarre rien. **Gérer ici** fait passer le fond dans l'île : l'app se ferme, son icône quitte la barre des menus et elle ne s'ouvre plus à la connexion ;
- l'île l'affiche et tu ouvres l'app OtterScreen : elle demande qui doit gérer le fond, et l'autre cède.

**OtterScreen à part (facultatif).** Pour n'avoir que les fonds d'écran, sans l'île : [OtterScreen](https://github.com/RoYaL63/OtterScreen) est une petite app de barre des menus, à installer séparément. Avec OtterIsland, elle n'est pas nécessaire.

## Autorisations macOS

OtterIsland ne demande une autorisation **qu'au moment où une fonction en a besoin**. Toutes sont facultatives : sans elles, la fonction concernée est simplement indisponible. La page **Réglages › Autorisations** montre l'état de chacune et ouvre directement le bon panneau des Réglages Système.

| Autorisation | Pourquoi | Fonctions concernées | Où l'activer |
|---|---|---|---|
| **Accessibilité** | Simuler ⌘V, lire le texte affiché, les titres de fenêtres et les icônes de la barre des menus, ouvrir leur menu | Collage depuis le presse-papier, masquage des clés pendant le Live, touches affichées, titres de pages dans le Moniteur, icônes cachées de la barre des menus | Réglages Système › Confidentialité et sécurité › Accessibilité |
| **Surveillance des saisies** (avec l'Accessibilité) | Bloquer le clavier | Nettoyage du clavier | … › Surveillance des saisies |
| **Calendriers** et **Rappels** | Lire tes évènements et rappels | Agenda, prochain rendez-vous de l'accueil | … › Calendriers / Rappels |
| **Caméra** | Afficher l'image de la caméra | Miroir | … › Caméra |
| **Automatisation** (Spotify, Musique, System Events) | Lire le morceau en cours, piloter la lecture, demander un redémarrage | Musique, bouton « Redémarrer » du Moniteur | … › Automatisation |
| **Notifications** | Te prévenir à l'heure d'une alarme | Pense-bête, alarmes de l'agenda | … › Notifications |
| **Position** | Calculer le lever et le coucher du soleil, sur le Mac | Bouton « Soleil » de l'onglet OtterScreen | … › Service de localisation |
| **Ouverture au démarrage** | Se lancer à l'ouverture de session | Réglages › Général | Réglages Système › Général › Ouverture |

**Aucune autre autorisation** : pas d'enregistrement de l'écran, pas de micro (le bouton Micro des Contrôles coupe l'entrée audio sans jamais l'écouter), pas de contacts. La position, si tu l'accordes, n'est ni enregistrée ni envoyée.

> Après une mise à jour, macOS peut décocher une autorisation si l'app n'est pas signée avec une identité stable : décoche puis recoche-la. Les builds officielles sont signées pour l'éviter ([docs/SIGNING.md](docs/SIGNING.md)).

---

## Confidentialité : clés, comptes, données personnelles

**OtterIsland n'a besoin d'aucun compte, d'aucune clé API, d'aucun identifiant.** Rien n'est à configurer, rien n'est envoyé à un serveur d'OtterIsland — il n'y en a pas.

**Ce qui sort du Mac — uniquement :**

- **Recherche de mise à jour** : une requête à l'API publique GitHub (`api.github.com/repos/RoYaL63/OtterIsland/releases/latest`), au lancement si l'option est cochée, et le téléchargement de la mise à jour quand tu l'installes.
- **Pochette d'album** : téléchargée depuis l'adresse fournie par Spotify, pour l'afficher.

**Ce qui reste sur le Mac**, dans `~/Library/Application Support/OtterIsland/` :

| Fichier | Contenu | Pour l'effacer |
|---|---|---|
| `clipboard.json` | Les 30 derniers éléments copiés (hors mots de passe des gestionnaires) | Presse-papier › Vider |
| `screenshots.json` | Chemins des 40 dernières captures | Captures › Vider |
| `shelf.json` | Chemins des fichiers posés sur l'étagère | Étagère |
| `usage-history.json` | Consommation des apps sur 14 jours, et titres des pages web lors des emballements du navigateur | Moniteur › Historique › Effacer (désactivable) |

Les réglages sont dans les préférences macOS (`com.otterwise.otterisland`). **Aucun mot de passe, aucune clé, aucun jeton n'est stocké.** Le masquage du Live lit le texte à l'écran pour le recouvrir, sans jamais l'enregistrer.

---

## Mettre à jour · désinstaller

**Mettre à jour** : Réglages › Mise à jour › **Installer et redémarrer**. L'app se remplace elle-même, sans zip ni nouveau passage par Gatekeeper.

**Désinstaller** : quitte OtterIsland (menu 🦦 › Quitter), mets l'app à la corbeille, puis supprime si tu veux ses données :

```bash
rm -rf ~/Library/Application\ Support/OtterIsland ~/.otterisland
defaults delete com.otterwise.otterisland
```

---

## Compiler, forker, contribuer

```bash
git clone https://github.com/RoYaL63/OtterIsland.git
cd OtterIsland
brew install xcodegen
xcodegen generate        # génère OtterIsland.xcodeproj depuis project.yml
open OtterIsland.xcodeproj
```

Dans Xcode : target **OtterIsland** › Signing & Capabilities › ton équipe (ou « Sign to Run Locally »), puis ⌘R. macOS 14+ et Xcode 16 requis.

**Pour publier ton propre fork** :

1. Remplace `owner` / `repo` dans `Sources/OtterIsland/Features/Update/Updater.swift` — sinon ton app proposera les mises à jour de ce dépôt.
2. Change l'identifiant `com.otterwise.otterisland` dans `project.yml` (`bundleIdPrefix` et `PRODUCT_BUNDLE_IDENTIFIER`).
3. Publie une version : onglet **Actions › Release › Run workflow** avec le numéro de version (celui de `MARKETING_VERSION` dans `project.yml`). La signature stable est facultative : [docs/SIGNING.md](docs/SIGNING.md).

**Pour aller plus loin** : architecture dans [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), pistes dans [docs/ROADMAP.md](docs/ROADMAP.md). Les PR sont bienvenues.

---

## Forks de la communauté

Des utilisateurs adaptent OtterIsland à leur façon de travailler. Voici leurs versions : jette un œil avant de coder un module, il existe peut-être déjà.

| Fork | Par | Ce qu'il ajoute |
|---|---|---|
| [Bento](https://github.com/ProjetsElodie/Bento) | [@ProjetsElodie](https://github.com/ProjetsElodie) | Une version sans encoche : un panneau qui se déroule depuis la barre des menus, sa propre mascotte, et plusieurs modules repris ici — **pense-bête et alarmes**, **réveil avant un rendez-vous**, **santé de la batterie**, **suivi de Cowork**, lien de visio trouvé dans le lieu d'un évènement. Merci ! |
| *Le tien ici ?* | | |

**Pour ajouter ton fork** : ouvre une PR qui ajoute une ligne à ce tableau (lien vers ton dépôt, ton pseudo GitHub, une phrase sur ce qu'il apporte), ou signale-le dans les [issues](https://github.com/RoYaL63/OtterIsland/issues). Garde-le public pour que d'autres en profitent. Et si un de tes modules peut servir à tout le monde, propose-le aussi en PR sur ce dépôt : je l'intégrerai volontiers.

<sub>Licence [MIT](LICENSE) © 2026 Otterwise Solutions — fais-en ce que tu veux, en gardant la mention de licence. 🦦</sub>
