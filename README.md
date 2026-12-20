<div align="center">
  <img src="Resources/Hilo.png" width="128" alt="Icône Hilo : une petite île et deux nuages">
  <h1>Hilo</h1>
  <p><strong>Ton encoche, vivante.</strong><br>Une Dynamic Island pour Mac : musique, vidéos, minuteurs, fichiers et presse-papiers, autour de l’encoche.</p>
  <p>
    <a href="https://github.com/WazapCMD/Hilo/releases/latest"><img src="https://img.shields.io/github/v/release/WazapCMD/Hilo?label=version&color=0E97A8" alt="Dernière version"></a>
    <img src="https://img.shields.io/badge/macOS-14%2B-0B1F36" alt="macOS 14 ou plus">
    <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universel-0B1F36" alt="Apple Silicon et Intel">
    <a href="https://github.com/WazapCMD/Hilo/actions/workflows/tests.yml"><img src="https://github.com/WazapCMD/Hilo/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  </p>
  <p>
    <a href="https://github.com/WazapCMD/Hilo/releases/latest/download/Hilo-macOS.dmg"><strong>Télécharger</strong></a> ·
    <a href="https://wazapcmd.github.io/Hilo/">Site et vidéo</a> ·
    <a href="CHANGELOG.md">Nouveautés</a>
  </p>
  <a href="https://wazapcmd.github.io/Hilo/"><img src="docs/media/hilo-demo.jpg" width="760" alt="Vidéo de présentation de Hilo"></a>
</div>

## Ce que fait Hilo

Hilo transforme l’encoche de l’appareil photo du Mac en un petit panneau qui s’agrandit quand on le survole. Il reste discret dans la barre des menus, s’écarte tout seul des menus des applications et suit ce qui se passe sur le Mac.

| | |
| --- | --- |
| <img src="docs/img/shot-musique.png" width="400" alt="Lecteur de musique dans l’encoche"> | **Musique** : Spotify et Apple Music, pochette, paroles synchronisées, volume au défilement, mode plein écran karaoké. Espace et flèches pilotent la lecture, même écran verrouillé. |
| <img src="docs/img/shot-minuteur.png" width="400" alt="Minuteur dans l’encoche"> | **Minuteurs** : 1, 5, 10 ou 25 minutes en un clic, compte à rebours avant chaque rendez-vous du calendrier. |
| <img src="docs/img/shot-etagere.png" width="400" alt="Étagère de fichiers"> | **Étagère** : glisse des fichiers sur l’encoche, reprends-les plus tard ou envoie-les par AirDrop. |
| <img src="docs/img/shot-presse-papiers.png" width="400" alt="Historique du presse-papiers"> | **Presse-papiers** : les 10 derniers textes copiés, un clic pour les recopier. |

Et aussi : vidéos YouTube de Chrome et Safari, AirPods et leur batterie, appels et visios, jauges de volume et de luminosité, charge, météo, statistiques d’écoute de la semaine, et mise à jour en un clic avec notification.

## Installer

**Le plus simple** : colle cette ligne dans le Terminal. Elle télécharge la dernière version, vérifie son empreinte et sa signature, puis l’installe.

```sh
curl -fsSL https://wazapcmd.github.io/Hilo/install.sh | bash
```

**Ou à la main** : télécharge [Hilo-macOS.dmg](https://github.com/WazapCMD/Hilo/releases/latest/download/Hilo-macOS.dmg), glisse **Hilo.app** dans **Applications** et ouvre-le. Hilo est signé avec un certificat personnel, pas notarié par Apple : si macOS le bloque, va dans **Réglages Système → Confidentialité et sécurité** et clique **Ouvrir quand même** ([aide Apple](https://support.apple.com/fr-fr/102445)).

Ensuite, Hilo se met à jour tout seul : une notification annonce chaque nouvelle version, un clic l’installe et les autorisations sont conservées.

Configuration : **macOS 14 ou plus**, Apple Silicon ou Intel. Le Liquid Glass natif s’active sur macOS 26.

## Utiliser

Survole l’encoche, clique sur l’icône Hilo dans la barre des menus ou utilise **⌃⌥H**. Tout se règle dans **Réglages…** (⌘,). Un souci ? Menu Hilo → **Signaler un problème…**

<details>
<summary><strong>Mise en route de chaque fonction</strong></summary>

| Fonction | Mise en route |
| --- | --- |
| Musique | Spotify et Musique : Hilo suit celui qui joue. Autorise-le à les contrôler si macOS le demande. Sur l’encoche ouverte, défile pour le volume et balaie pour changer de titre. |
| Aujourd’hui | Active le **Calendrier** et la **Météo** dans les réglages. Un compte à rebours apparaît dix minutes avant chaque rendez-vous. |
| Étagère | Glisse des fichiers sur l’encoche. Reprends-les en les faisant glisser, ou envoie-les par **AirDrop**. L’onglet **Presse-papiers** garde les 10 derniers textes copiés. |
| Plein écran | **Mode musique plein écran** : pochette en 3D et paroles en karaoké quand les paroles synchronisées sont activées. Espace met en pause, les flèches changent de titre. |
| Statistiques | Réglages → **Écoute** : minutes, morceaux et artistes de la semaine. |
| Appareils | Volume et luminosité, AirPods avec leur batterie, appels et visios (micro ou caméra actifs) avec la durée, animation de charge. |
| Minuteur rapide | Onglet **Temps** : 1, 5, 10 ou 25 minutes, sans ouvrir Horloge. |
| Vidéos | Choisis **Vidéos de Chrome** ou **Vidéos de Safari**. Autorise le navigateur dans **Confidentialité et sécurité → Automatisation**, puis active **Autoriser JavaScript dans les événements AppleScript** dans les options développeur du navigateur. |
| Horloge | Pour le chronomètre et ses commandes, laisse l’onglet **Chronomètre** ouvert dans Horloge et autorise Hilo dans **Accessibilité**. |
| Notes | Sélectionne une note dans Apple Notes, puis clique sur **Afficher la sélection** dans Hilo (accès à Notes dans **Automatisation**). |
| Alertes | Active **Alertes depuis Raccourcis**, puis utilise l’action **Ouvrir les URL** avec par exemple `ilot://activity?kind=message&title=Message%20re%C3%A7u`. Valeurs reconnues : `notice`, `message`, `call`. |
| Écran verrouillé | **Média au verrouillage** affiche la pochette ou la miniature, l’heure et les commandes. Touch ID reste géré par macOS. Fonction expérimentale (interface interne de macOS). |

</details>

<details>
<summary><strong>Données et vie privée</strong></summary>

Tout reste sur le Mac, sauf ce qui est indiqué ici. Les options qui envoient quelque chose sont désactivées à l’installation.

- **Paroles synchronisées** : envoie à [LRCLIB](https://lrclib.net/docs) le titre, l’artiste, l’album et la durée du morceau.
- **Météo** : envoie à [Open-Meteo](https://open-meteo.com) une position arrondie au kilomètre, ou la ville saisie.
- **Aperçus de Messages** : peut demander l’**Accès complet au disque**. La base locale est lue en lecture seule ; rien n’est conservé ni envoyé.
- **Calendrier** : lu localement, rien ne quitte le Mac.
- **Presse-papiers** : en mémoire seulement, vidé quand Hilo quitte ; les contenus marqués privés par les gestionnaires de mots de passe sont ignorés.
- **Statistiques d’écoute** : 60 jours sur ce Mac uniquement, effaçables dans Réglages → Écoute.
- **Mises à jour** : l’API publique de GitHub est interrogée au plus toutes les six heures ; l’empreinte SHA-256 et la signature sont vérifiées avant l’installation.
- **Vidéos** : lecture du titre et de l’état de la vidéo dans le navigateur ; pour YouTube, la miniature vient du service d’images de YouTube.

</details>

## Sous le capot

Application native écrite en **Swift**, **SwiftUI** et **AppKit**, sans dépendance externe, compilée avec `swiftc` (pas de projet Xcode).

| Dossier | Contenu |
| --- | --- |
| [`Sources/`](Sources) | L’application : fenêtre de l’île, musique (AppleScript), vidéos du navigateur, appareils, écran verrouillé, réglages, mises à jour |
| [`Tests/`](Tests) | Tests de fumée et captures de référence, lancés à chaque push par [GitHub Actions](.github/workflows/tests.yml) |
| [`Scripts/`](Scripts) | Tests, empaquetage universel, publication et montage de la vidéo de présentation |
| [`docs/`](docs) | Le [site](https://wazapcmd.github.io/Hilo/) (GitHub Pages, île en 3D avec Three.js) et l’installateur en une ligne |

<details>
<summary><strong>Compiler soi-même</strong></summary>

Installe les outils de ligne de commande Apple, clone le dépôt, puis :

```sh
./Scripts/test.sh     # tests
./installer.sh        # compile et installe dans ~/Applications
open ~/Applications/Hilo.app
```

Le mode **Démo** permet de vérifier le panneau sans ouvrir Spotify. Pour l’archive universelle : `./Scripts/package.sh` (écrit dans `dist/`). Pour une diffusion signée **Developer ID** et notariée :

```sh
ILOT_SIGN_IDENTITY="Developer ID Application: NOM (TEAMID)" \
ILOT_NOTARY_PROFILE="profil-hilo" ./Scripts/package.sh
```

</details>

## Crédits

Créé par [WazapCMD](https://github.com/WazapCMD). La présentation de l’écran verrouillé s’appuie sur les travaux de [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) et [Glance](https://github.com/DesusLove/Glance/blob/main/glance/NotchOverlay/NotchSkyLight.swift) ; la [mention MIT de SkyLightWindow](Resources/SkyLightWindow-LICENSE.txt) accompagne Hilo.
