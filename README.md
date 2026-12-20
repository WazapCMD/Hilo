<div align="center">
  <img src="Resources/Hilo.png" width="160" alt="Icône Hilo représentant une petite île et deux nuages">
  <h1>Hilo</h1>
  <p>Ton encoche devient vivante : musique, vidéos, calendrier, météo, AirPods, appels, fichiers et minuteurs, en verre liquide.</p>
  <p><a href="https://github.com/WazapCMD/Hilo/releases/latest">Télécharger Hilo pour macOS</a> · <a href="https://wazapcmd.github.io/Hilo/">Site de Hilo</a></p>
  <p><a href="https://github.com/WazapCMD/Hilo/actions/workflows/tests.yml"><img src="https://github.com/WazapCMD/Hilo/actions/workflows/tests.yml/badge.svg" alt="Tests"></a></p>
</div>

## Installer Hilo

1. Télécharge [Hilo-macOS.dmg](https://github.com/WazapCMD/Hilo/releases/latest/download/Hilo-macOS.dmg) (toujours la dernière version) depuis GitHub et ouvre-le dans le Finder.
2. Glisse **Hilo.app** sur le raccourci **Applications** dans la fenêtre du disque.
3. Dans **Applications**, ouvre **Hilo.app**. Son icône apparaît dans la barre des menus.

Hilo est signé avec un certificat personnel et n’est pas notarié par Apple. Si macOS indique simplement qu’il ne peut pas vérifier le développeur, il peut proposer **Ouvrir quand même** dans **Réglages Système → Confidentialité et sécurité** après la première tentative. Utilise cette option uniquement pour le fichier téléchargé depuis la publication officielle. [Procédure Apple](https://support.apple.com/fr-fr/102445).

**Mises à jour** : une fois installé, Hilo vérifie tout seul les nouvelles versions. Quand une mise à jour sort, l’encoche l’annonce : clique sur **Mettre à jour**, Hilo vérifie le fichier, se remplace et redémarre. Les autorisations déjà accordées sont conservées.

L’archive ZIP universelle et les sources sont aussi disponibles sur la [page de la version](https://github.com/WazapCMD/Hilo/releases/tag/v1.3.0).

Hilo nécessite **macOS 14 ou ultérieur**. L’archive universelle contient les exécutables Apple Silicon et Intel. Le Liquid Glass natif s’active sur macOS 26 et Hilo utilise un matériau translucide sur les versions précédentes. L’écran verrouillé utilise une interface interne de macOS et reste expérimental.

## Utilisation

Survole l’encoche, clique sur l’icône Hilo dans la barre des menus ou utilise le raccourci **⌃⌥H**. Tout se règle dans **Réglages…** (⌘,), y compris l’ouverture automatique à l’ouverture de session. Un souci ? Menu Hilo → **Signaler un problème…**

| Fonction | Mise en route |
| --- | --- |
| Musique | Spotify et Musique (Apple Music) : Hilo suit celui qui joue. Autorise-le à les contrôler si macOS le demande. Sur l’encoche ouverte, défile pour le volume et balaie pour changer de titre. |
| Aujourd’hui | Active le **Calendrier** et la **Météo** dans les réglages. Un compte à rebours apparaît dix minutes avant chaque rendez-vous. |
| Étagère | Glisse des fichiers sur l’encoche. Reprends-les en les faisant glisser, ou envoie-les par **AirDrop**. L’onglet **Presse-papiers** garde les 10 derniers textes copiés : un clic les recopie. |
| Plein écran | **Mode musique plein écran** : pochette en 3D et paroles en karaoké quand les paroles synchronisées sont activées. |
| Statistiques | Réglages → **Écoute** : minutes, morceaux et artistes de la semaine. |
| Appareils | Jauges de volume et de luminosité, connexion des AirPods avec leur batterie, appels et visio (micro ou caméra actifs) avec la durée, animation de charge. |
| Minuteur rapide | Onglet **Temps** : 1, 5, 10 ou 25 minutes, sans ouvrir Horloge. |
| Vidéos | Choisis **Vidéos de Chrome** ou **Vidéos de Safari** dans Hilo. Autorise le navigateur dans **Confidentialité et sécurité → Automatisation**, puis active **Autoriser JavaScript dans les événements AppleScript** dans les options développeur du navigateur. Hilo suit les vidéos HTML5 de l’onglet actif, dont YouTube. |
| Horloge | Le minuteur peut apparaître quand son état local est lisible. Pour le chronomètre et ses commandes, laisse l’onglet **Chronomètre** ouvert dans Horloge et autorise Hilo dans **Accessibilité**. macOS peut redemander cette autorisation après une mise à jour ad hoc. |
| Notes | Sélectionne une note dans Apple Notes, puis clique sur **Afficher la sélection** dans Hilo. Cette lecture demande l’accès à Notes dans **Automatisation**. |
| Alertes | Active **Alertes depuis Raccourcis** pour recevoir des signalements explicites. Exemple de lien pour l’action **Ouvrir les URL** d’un raccourci : `ilot://activity?kind=message&title=Message%20re%C3%A7u`. Les valeurs reconnues sont `notice`, `message` et `call`. |

**Média au verrouillage** ajoute une scène avec la pochette ou la miniature, l’heure et les commandes. La vidéo continue dans le navigateur. Touch ID reste géré par macOS. Ouvre **Aperçu du verrouillage** pour voir la composition depuis le bureau. Le maintien de l’écran dépend d’une lecture récente et cesse lorsque la scène se ferme ou que la lecture s’arrête.

### Données et autorisations

- **Paroles synchronisées** est désactivé à l’installation. Si tu l’actives, Hilo envoie à [LRCLIB](https://lrclib.net/docs) le titre, l’artiste, l’album et la durée du morceau. Les résultats restent en mémoire pendant la session.
- **Aperçus automatiques de Messages** est désactivé à l’installation. L’option peut demander l’**Accès complet au disque**, une autorisation macOS plus large que Messages. Hilo lit la base locale en lecture seule et affiche brièvement les nouveaux messages dans la session ouverte. Il ne conserve ni n’envoie les aperçus.
- **Météo** est désactivée à l’installation. Si tu l’actives, Hilo envoie à [Open-Meteo](https://open-meteo.com) une position arrondie au kilomètre, ou la ville saisie.
- **Calendrier** est désactivé à l’installation. Les événements sont lus localement et ne quittent pas le Mac.
- **Presse-papiers** : les 10 derniers textes copiés restent en mémoire et disparaissent quand Hilo quitte. Les contenus marqués privés par les gestionnaires de mots de passe sont ignorés. Désactivable dans Réglages → Général.
- **Statistiques d’écoute** : titre, artiste et durée d’écoute des 60 derniers jours, stockés uniquement sur ce Mac. Effaçables dans Réglages → Écoute.
- **Mises à jour** : Hilo interroge l’API publique de GitHub au plus toutes les six heures, puis vérifie l’empreinte SHA-256 et la signature du fichier avant de l’installer.
- L’intégration vidéo lit l’état et le titre de la vidéo de l’onglet actif et exécute les commandes Lecture/Pause sur cet onglet. Pour YouTube, elle charge la miniature depuis le service d’images de YouTube.

## Compiler localement

Installe les outils de ligne de commande Apple, puis télécharge et décompresse l’archive source de la [version GitHub](https://github.com/WazapCMD/Hilo/releases/latest). Dans le Terminal, place-toi dans ce dossier et lance :

```sh
./Scripts/test.sh
./installer.sh
open ~/Applications/Hilo.app
```

Le mode **Démo** permet de vérifier le panneau sans ouvrir Spotify.

### Créer l’archive universelle

```sh
./Scripts/package.sh
```

Le script écrit les archives dans `dist/`. Pour une diffusion signée par un **Developer ID** et notariée, configure au préalable le certificat et le profil notarytool dans le trousseau :

```sh
ILOT_SIGN_IDENTITY="Developer ID Application: NOM (TEAMID)" \
ILOT_NOTARY_PROFILE="profil-hilo" ./Scripts/package.sh
```

## Crédits

La présentation expérimentale du verrouillage s’appuie sur les travaux de [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) et [Glance](https://github.com/DesusLove/Glance/blob/main/glance/NotchOverlay/NotchSkyLight.swift). La [mention MIT de SkyLightWindow](Resources/SkyLightWindow-LICENSE.txt) accompagne Hilo.
