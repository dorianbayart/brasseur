<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Icône de l'app Brasseur">
</p>

<h1 align="center">Brasseur</h1>

<p align="center"><a href="https://brasseur.0xdba.dev/fr/"><strong>brasseur.0xdba.dev</strong></a> · <a href="README.md">English</a> · Français</p>

<p align="center">
  <strong>Homebrew en pilote automatique</strong><br>
  Homebrew gère vos paquets, Brasseur gère Homebrew. Cette app gratuite et libre, dans la
  barre des menus de macOS, garde vos apps et vos formules Homebrew à jour à votre place,
  sans une ligne de commande. On l'installe, puis on l'oublie.
</p>

<p align="center">
  <a href="https://github.com/dorianbayart/brasseur/releases/latest"><img alt="Télécharger la dernière version" src="https://img.shields.io/github/v/release/dorianbayart/brasseur?label=t%C3%A9l%C3%A9charger&color=DB7319"></a>
  <img alt="macOS 15 ou plus" src="https://img.shields.io/badge/macOS-15%2B-555">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-555">
  <a href="LICENSE"><img alt="Licence AGPL-3.0" src="https://img.shields.io/badge/licence-AGPL--3.0-blue"></a>
  <a href="https://github.com/sponsors/dorianbayart"><img alt="Soutenir Brasseur sur GitHub Sponsors" src="https://img.shields.io/badge/soutenir-%E2%99%A5-EA4AAA?logo=githubsponsors&logoColor=white"></a>
</p>

<p align="center">
  <img src="docs/images/hero.jpg" alt="Brasseur, Homebrew en pilote automatique : la fenêtre des mises à jour Homebrew et le menu de la barre des menus de macOS">
</p>

```sh
brew install dorianbayart/tap/brasseur
```

## Pourquoi Brasseur

Avec Homebrew, chaque mise à jour se fait à la main, dans le terminal. Il faut savoir
que `brew update` ne met rien à jour, que les apps se mettent à jour avec `--cask`, et
que certaines n'apparaissent qu'avec `--greedy`. Après la mise à jour d'un service, il
faut encore le redémarrer avec `brew services restart` : une commande de plus à
connaître et à taper. Et il faut penser à faire tout ça régulièrement. Résultat : on
oublie, et les paquets prennent du retard.

Avec Brasseur, on installe l'app et on l'oublie. Elle se lance à l'ouverture de session
et travaille en silence dans la barre des menus : elle vérifie les nouvelles versions,
installe chaque mise à jour dès qu'elle le peut, sans déranger vos apps ouvertes ni vos
services, et fait le ménage de temps en temps. Elle se met même à jour elle-même. Rien à
taper, rien à retenir : tout reste à jour, tout le temps.

Elle fait aussi attention à ce qui tourne sur le Mac :

- une app ouverte est fermée proprement, mise à jour, puis relancée ;
- un programme en cours d'utilisation n'est jamais mis à jour pendant que vous vous en
  servez ;
- un service brew mis à jour est redémarré.

## Fonctionnalités

### Mises à jour Homebrew automatiques

- **Vérification en fond** : `brew update` et `brew outdated` se lancent tout seuls, de
  toutes les heures à une fois par jour.
- **Mise à jour automatique** : les formules et les casks se mettent à jour en fond, sans
  terminal ni commande à taper.
- **Toutes les apps** : celles qui se mettent d'habitude à jour elles-mêmes (Chrome,
  Slack, VS Code…) sont mises à jour aussi, alors qu'un simple `brew upgrade` les laisse de
  côté (`--greedy`).
- **Taps compris** : `brew update` rafraîchit tous les taps, et les paquets des taps tiers
  (`brew tap`) sont mis à jour comme les autres.
- **Services redémarrés** : un service `brew services` est redémarré après sa mise à jour.
- **Ménage régulier** : `brew cleanup` tous les 7 jours, en fond.
- **Notifications** : l'icône de la barre des menus affiche le nombre de mises à jour en
  attente. En option : un badge sur l'icône du Dock et une notification quand de nouvelles
  versions sortent.
- **Brasseur se met à jour lui-même** : installé avec Homebrew, il se tient à jour lui
  aussi.

### Sans gêner ce qui tourne

- **Apps ouvertes** : la mise à jour automatique attend que l'app soit fermée. Quand vous
  cliquez sur « Tout mettre à jour », les apps ouvertes sont fermées proprement, mises à
  jour, puis relancées. Ou laissées de côté, au choix.
- **Programmes utilisés** : un outil en ligne de commande ou un service n'est jamais mis à
  jour pendant qu'il tourne. « Tout mettre à jour sauf les paquets utilisés » s'occupe du
  reste en un clic.
- **Mot de passe administrateur** : les apps qui en ont besoin (installées par `.pkg`)
  ne sont jamais mises à jour automatiquement. Le mot de passe est demandé au moment du
  clic, puis oublié à la fin de l'opération.
- **Paquets épinglés et ignorés** : un paquet épinglé avec `brew pin`, ou ignoré d'un clic
  droit, est exclu des mises à jour groupées.

### Une interface complète pour Homebrew

- **Mises à jour** : apps, formules et dépendances, avec des pastilles qui disent l'état de
  chaque paquet. On met à jour un paquet, la sélection ou tout.
- **Paquets installés** : version, taille, emplacement et programme qui l'utilise. Filtres
  par apps, par formules ou par paquets utilisés. Désinstallation, avec `--zap` en option
  pour les casks.
- **Recherche et installation** : recherche dans les formules et les casks Homebrew, par
  nom et par description, puis installation en un clic.
- **Paquets obsolètes** : quand un paquet est déprécié ou désactivé dans Homebrew,
  Brasseur explique pourquoi et par quoi Homebrew conseille de le remplacer.
- **Entretien** : `brew cleanup`, `brew autoremove` et `brew doctor` depuis le menu Brew.
- **Journal** : la sortie de chaque commande brew, en direct. En cas d'échec, un bandeau
  mène au journal.
- **Une opération à la fois** : tout ce qui modifie brew passe par une file, dans l'ordre.
  « Arrêter » (⌘.) interrompt l'opération en cours et vide la file.

### Léger en tâche de fond

- Les commandes lancées en fond tournent en priorité basse (`taskpolicy`), et brew ne
  télécharge qu'un fichier à la fois.
- Les vérifications sont mises en pause hors ligne, puis relancées au retour du réseau et
  après une mise en veille.
- Rien n'est mis à jour pendant que le Mac est en veille.
- Une mise à jour qui échoue est retentée plus tard, toute seule.

### Simple à régler

- **Tout se règle, simplement** : fréquence des vérifications, mise à jour automatique,
  apps ouvertes, services, icône du Dock… Quelques options claires, rien de plus.
- **Lancement à l'ouverture de session** : Brasseur se lance quand vous ouvrez votre session
  et attend dans la barre des menus.
- **En français et en anglais** : l'app est disponible dans les deux langues et prend
  celle de macOS.

### Vie privée et logiciel libre

- Pas de compte, pas de statistiques, pas de serveur. Brasseur télécharge seulement les
  icônes des paquets, sur leur site ; tout le reste est fait par Homebrew.
- Logiciel libre, sous licence AGPL-3.0.

## Mises à jour

<img src="docs/images/updates.png" alt="Brasseur : liste des mises à jour Homebrew disponibles pour les apps et les formules">

Les apps d'abord, puis les formules, puis les dépendances. On met à jour un paquet, la
sélection, tout, ou **tout sauf les paquets utilisés**. Chaque paquet porte des
pastilles qui disent son état : `utilisé`, `service`, `admin`, `épinglé`, `ignoré`,
`obsolète`…

Un paquet est « utilisé » si l'un de ses exécutables tourne (chemin réel sous
`Cellar/`, `Caskroom/` ou dans son `.app`) ou si son service brew est démarré.

## Dans la barre des menus

<img src="docs/images/menu.png" width="440" align="right" alt="Menu de Brasseur dans la barre des menus de macOS, avec les mises à jour Homebrew en attente">

L'icône affiche le nombre de mises à jour en attente.

- **Un clic** ouvre le menu : la liste des mises à jour, « Tout mettre à jour »,
  « Rechercher des mises à jour », les réglages.
- **Un double-clic** ouvre la fenêtre.

En option : badge sur l'icône du Dock et notification quand de nouvelles versions
sortent.

Fermer la fenêtre ne quitte pas l'app : Brasseur reste dans la barre des menus.

<br clear="right">

## Paquets installés

<img src="docs/images/installed.png" alt="Brasseur : liste des paquets Homebrew installés, avec leur version et leur taille">

Tous les paquets avec leur version et leur taille, filtrables par type (formules,
casks) ou par état (utilisés). Les dépendances sont masquées par défaut. Une fiche
détaillée s'ouvre en sélectionnant un paquet ; on peut le désinstaller (avec `--zap` en
option pour les casks).

## Rechercher et installer

<img src="docs/images/search.png" alt="Brasseur : recherche d'un paquet dans Homebrew, avec sa fiche et le bouton d'installation">

Recherche par nom et par description, triée par pertinence puis par ordre alphabétique.
La fiche donne la version, le site, les dépendances et les avertissements. Si un paquet
est déprécié ou désactivé dans Homebrew, elle explique pourquoi et par quoi le
remplacer. Installation en un clic.

## Réglages

<img src="docs/images/settings.png" width="440" align="right" alt="Réglages de Brasseur : vérification et mise à jour automatiques de Homebrew">

- **Vérification automatique** : `brew update` à intervalle réglable. Elle est mise en
  pause hors ligne, relancée au retour du réseau et après une mise en veille, puis
  retentée 15 min après un échec.
- **Mise à jour automatique** : ce qui n'est pas utilisé, ignoré, épinglé ni protégé
  par le mot de passe administrateur se met à jour seul, mais jamais pendant que le Mac
  est en veille. Un échec est retenté au bout de 6 h, ou de 15 min si le téléchargement
  a été coupé.
- **Apps ouvertes** : les fermer puis les relancer, ou les laisser de côté.
- **Services** : redémarrer ceux qui ont été mis à jour.
- **Application** : icône dans le Dock, ouverture de la fenêtre et lancement à
  l'ouverture de session.

<br clear="right">

## En coulisses

- Si l'image disque d'une app est occupée pendant sa mise à jour, Brasseur réessaie une
  fois 20 s plus tard.
- Un partage réseau qui ne répond plus bloque les recherches Spotlight, et donc brew.
  Après 10 s, Brasseur arrête la recherche bloquée et indique les partages en cause.
- Raccourcis clavier : ⌘R recherche les mises à jour, ⇧⌘U met tout à jour sauf les paquets
  utilisés, ⌘. arrête l'opération en cours.

## Installer

Il faut macOS 15 ou plus, sur un Mac Apple silicon, et [Homebrew](https://brew.sh).

```sh
brew install dorianbayart/tap/brasseur
```

Brasseur se met ensuite à jour tout seul : quand il n'y a plus d'autre mise à jour à faire et
qu'aucune de ses fenêtres n'est ouverte, il se ferme, se met à jour et se relance.

Sans Homebrew, on peut aussi télécharger `Brasseur-<version>.zip` depuis les
[Releases](https://github.com/dorianbayart/brasseur/releases/latest) et placer `Brasseur.app`
dans `~/Applications` ou `/Applications`. Dans ce cas, il ne se met pas à jour tout seul.

L'app n'est pas signée par un compte développeur Apple. Installée avec Homebrew, elle s'ouvre
directement. Téléchargée à la main, macOS la bloque au premier lancement : pour l'autoriser,
ouvrir Réglages Système › Confidentialité et sécurité › « Ouvrir quand même », ou retirer la
quarantaine :

```sh
xattr -dr com.apple.quarantine ~/Applications/Brasseur.app
```

Pour le désinstaller, avec ses réglages :

```sh
brew uninstall --zap brasseur
```

## Questions fréquentes

### Comment mettre à jour automatiquement tous ses paquets Homebrew ?

Installez Brasseur, cochez « Lancer à l'ouverture de session », et oubliez-le : il lance
`brew update` tout seul, puis met à jour chaque formule et chaque cask qui n'est pas
utilisé. Pas de tâche cron, d'agent
launchd ou de script à écrire, et aucune commande à retenir.

### Quelle différence entre `brew update` et `brew upgrade` ?

`brew update` télécharge seulement la dernière liste des paquets : il ne met rien à jour.
C'est `brew upgrade` qui installe les nouvelles versions. Brasseur fait les deux à votre
place, et s'occupe aussi des apps (casks), des apps qui se mettent à jour elles-mêmes
(`--greedy`) et des services brew.

### Brasseur met-il à jour Chrome, Slack ou VS Code ?

Oui, s'ils ont été installés avec Homebrew. Ces apps se mettent à jour elles-mêmes, donc
un simple `brew upgrade` les laisse de côté. Brasseur les met à jour comme les autres
paquets, dès qu'elles sont fermées.

### Brasseur met-il à jour une app ou un outil que j'utilise ?

Pas automatiquement. Un programme n'est jamais mis à jour pendant qu'il tourne : il l'est
dès qu'il n'est plus utilisé. Quand vous cliquez vous-même sur « Tout mettre à
jour », les apps ouvertes sont fermées, mises à jour, puis relancées (une option qu'on peut
désactiver dans les réglages).

### Brasseur est-il une interface graphique pour Homebrew ?

Oui, et plus encore. On peut y parcourir, chercher, installer, mettre à jour et
désinstaller des paquets, dans une vraie fenêtre macOS. Mais surtout, on n'a pas besoin
de l'ouvrir : Brasseur s'occupe des mises à jour tout seul, depuis la barre des menus.

### Brasseur fonctionne-t-il sur un Mac Intel ?

Pas pour l'instant : il faut un Mac Apple silicon avec macOS 15 ou plus.

### Brasseur collecte-t-il des données ?

Non. Pas de compte, pas de statistiques, pas de serveur. Brasseur télécharge seulement
les icônes des paquets, sur leur site ; tout le reste est fait par Homebrew.

## Construire

Seuls les Command Line Tools sont nécessaires (pas Xcode). Il faut macOS 15 ou plus.

```sh
./scripts/build.sh           # construit build/Brasseur.app
./scripts/build.sh install   # copie dans ~/Applications et relance
```

Diagnostic sans interface : `~/Applications/Brasseur.app/Contents/MacOS/Brasseur --selftest`.

## Publier une version

Pousser un tag `v*` : la CI GitHub construit l'app et publie une release avec le zip. Dans
l'heure, le tap [dorianbayart/homebrew-tap](https://github.com/dorianbayart/homebrew-tap) passe
à la nouvelle version, et les Brasseur installés avec Homebrew se mettent à jour.

```sh
git tag v1.0.1 && git push origin v1.0.1
```

La CI ne garde que les 3 dernières releases (les tags restent). Elle ne conserve aucun
artefact ni cache GitHub Actions, pour ne pas remplir le quota de stockage. Lancée à la
main (onglet Actions), elle vérifie seulement que l'app se construit.

## Licence

Copyright © 2026 Dorian Bayart.

Brasseur est un logiciel libre, publié sous la licence
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

Vous pouvez l'utiliser, l'étudier, le modifier et le redistribuer. En échange, toute
version modifiée que vous distribuez, ou que vous faites utiliser à d'autres à travers
un réseau, doit être publiée sous la même licence, avec son code source complet.
Personne ne peut donc reprendre Brasseur dans un produit fermé.

Brasseur n'est pas lié au projet Homebrew.
