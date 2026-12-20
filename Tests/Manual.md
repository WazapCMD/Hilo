# Vérifier Hilo sur un Mac

Utilise le même paquet à chaque essai. Note le modèle, la version de macOS, la présence d’une encoche et la version de Hilo. Pour le premier lancement, utilise un nouveau compte de test ou retrouve l’écran dans **Découvrir Hilo…**.

| Configuration | Points à vérifier |
| --- | --- |
| Apple Silicon avec encoche et macOS 26 | L’encoche épouse la partie supérieure. Le fond reste lisible sur une fenêtre claire et une fenêtre sombre. |
| Apple Silicon sans encoche ou avec écran externe | La capsule s’ouvre au centre sous la barre des menus. Vérifie le passage d’un écran à l’autre et l’absence de zone cliquable en dehors du panneau. |
| Intel avec macOS 14 ou ultérieur | L’application se lance depuis Applications. La démo, les onglets et la lecture Spotify répondent. |
| macOS 14 ou 15 | Le fond translucide de secours s’affiche. Les réglages Réduire les animations et Réduire la transparence sont respectés. |

## Parcours

1. Installer depuis le DMG avec le Finder. Ouvrir Hilo, essayer la démo, avancer dans le morceau et quitter la démo. Relancer Hilo et vérifier que l’accueil se retrouve dans le menu.
2. Choisir un navigateur dans Hilo et vérifier successivement le navigateur fermé, une fenêtre sans vidéo, un refus d’Automatisation et l’option JavaScript désactivée. Une fois les autorisations accordées, lancer YouTube et vérifier pause puis reprise depuis Hilo.
3. Vérifier la lisibilité avec **Augmenter le contraste**, puis **Réduire la transparence**. Enlever les deux réglages si elles étaient désactivées au départ.
4. Si Accessibilité est configurée, lancer un chronomètre dans Horloge et vérifier **Arrêter → Reprendre → Arrêter → Remettre à zéro** depuis Hilo.
5. Avec **Média au verrouillage** activé, vérifier le rendu Spotify, puis la vignette et le bouton Pause pour une vidéo active. Vérifier que Touch ID déverrouille toujours via macOS. Quitter Hilo et confirmer que la scène disparaît.

## Tests locaux

```sh
./Scripts/test.sh
ILOT_TEST_ARCH=x86_64 ./Scripts/test.sh
```

Le second test sur un Mac Apple Silicon suppose que Rosetta est installée. Il couvre le code compilé pour Intel sur cette machine. Le parcours de la première table s’effectue sur un Mac Intel réel.
