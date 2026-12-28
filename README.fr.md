<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Icône de l'app Brasseur">
</p>

<h1 align="center">Brasseur</h1>

<p align="center">
  <strong>Homebrew en pilote automatique.</strong> Une app gratuite et libre, dans la barre
  des menus de macOS, qui met à jour vos formules et vos casks Homebrew toute seule, sans
  casser ce qui tourne.
</p>

<p align="center">
  <a href="https://github.com/dorianbayart/brasseur/releases/latest"><img alt="Télécharger la dernière version" src="https://img.shields.io/github/v/release/dorianbayart/brasseur?label=t%C3%A9l%C3%A9charger&color=DB7319"></a>
  <img alt="macOS 15 ou plus" src="https://img.shields.io/badge/macOS-15%2B-555">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-555">
  <a href="LICENSE"><img alt="Licence AGPL-3.0" src="https://img.shields.io/badge/licence-AGPL--3.0-blue"></a>
</p>

<p align="center">
  <a href="https://brasseur.0xdba.dev/fr/"><strong>Site</strong></a> ·
  <a href="https://brasseur.0xdba.dev/fr/guides/">Guides Homebrew</a> ·
  <a href="https://brasseur.0xdba.dev/fr/comparatif/">Comparatif</a> ·
  <a href="README.md">English</a>
</p>

<p align="center">
  <img src="docs/images/hero.jpg" alt="Brasseur, Homebrew en pilote automatique : la fenêtre des mises à jour Homebrew et le menu de Brasseur dans la barre des menus de macOS">
</p>

```sh
brew install dorianbayart/tap/brasseur
```

Ouvrez ensuite Brasseur et cochez **Lancer à l'ouverture de session** dans ses réglages.
Par défaut, il cherche les mises à jour toutes les 4 heures et met à jour chaque paquet
qui n'est pas utilisé. Les deux se règlent ou se désactivent au même endroit.

## Ce que fait Brasseur

- **Il met Homebrew à jour tout seul :** `brew update`, puis la mise à jour des formules
  et des casks en arrière-plan, y compris les apps qui se mettent à jour elles-mêmes
  (`--greedy`) et les paquets des taps tiers.
- **Il ne casse jamais ce qui tourne :** un outil, une app ou un service utilisé n'est mis
  à jour qu'une fois que vous ne vous en servez plus. **Tout mettre à jour** ferme
  proprement les apps ouvertes, les met à jour, puis les relance.
- **Il gère les services brew :** il les redémarre après leur mise à jour, et montre ceux
  qui tournent, avec leurs ports. Démarrez ou arrêtez un service, ou choisissez s'il se
  lance à l'ouverture de session, depuis la fenêtre ou directement depuis la barre des
  menus.
- **Il s'occupe aussi des apps installées à la main :** Brasseur repère celles que Homebrew
  connaît. Un clic sur **Confier**, et elles sont mises à jour avec le reste. Vos données
  et vos réglages restent en place.
- **Jamais de fenêtre de mot de passe surprise :** certaines apps demandent le mot de passe
  administrateur pour se mettre à jour, celles installées par un `.pkg` par exemple.
  Brasseur le demande, ou votre empreinte, seulement quand vous cliquez, puis le garde
  15 minutes : une série de mises à jour ne le demande qu'une fois.
- **Il peut attendre avant de mettre à jour une app :** 24 heures ou 3 jours après la
  sortie d'une version, pour réduire le risque d'en installer une infectée. Désactivé par
  défaut.
- **Des téléchargements optimisés et préparés :** Brasseur peut télécharger les mises à
  jour avant de les installer, 15 minutes avant la fin du délai s'il y en a un. Dans une
  série de mises à jour, l'app suivante se télécharge pendant que la précédente
  s'installe. Activé par défaut.
- **Il installe les mêmes apps sur un autre Mac :** exportez la liste de vos apps, importez-la
  sur l'autre Mac, et choisissez ce que Brasseur y installe.
- **Une vraie interface pour Homebrew :** mises à jour, paquets installés, recherche,
  installation, désinstallation, `brew cleanup`, `brew autoremove`, `brew doctor`, et la
  sortie de chaque commande en direct.
- **Léger et discret :** priorité basse, un téléchargement à la fois, pas de compte, pas
  de statistiques, pas de serveur. En français et en anglais.

<p align="center">
  <img src="docs/images/updates.png" alt="Fenêtre de Brasseur avec les mises à jour Homebrew disponibles pour les apps et les formules, et la pastille « utilisé »">
</p>

<p align="center">
  <img src="docs/images/menu.png" width="440" alt="Menu de Brasseur dans la barre des menus de macOS pendant une mise à jour Homebrew : une chope de bière qui se remplit, et l'état de chaque paquet">
</p>

## Comment ça marche

Brasseur se contente de piloter la commande `brew` que vous avez déjà (`/opt/homebrew` ou
`/usr/local`). Il n'a pas de base de paquets à lui.

**La vérification.** À l'intervalle choisi (4 heures, 1 jour ou 7 jours ; 4 heures par
défaut), Brasseur lance `brew update`, puis lit l'état de vos
paquets avec `brew info --json=v2 --installed`, `brew outdated --json=v2 --greedy` et
`brew services list --json`. Sans réseau, les vérifications sont en pause. Elles
reprennent au retour du réseau ou à la sortie de veille, et une vérification qui échoue
est relancée 15 minutes plus tard.

**Savoir ce qui est utilisé.** Toutes les 10 secondes, et chaque fois qu'une app s'ouvre
ou se ferme, Brasseur liste les processus en cours et retrouve le chemin réel de chaque
exécutable. Un processus lancé depuis `Cellar/<formule>`, depuis `Caskroom/<cask>` ou
depuis une `.app` installée par un cask marque ce paquet comme utilisé. Un service brew
démarré aussi. Les extensions lancées par macOS (widgets…) sont signalées, mais ne
bloquent pas la mise à jour.

**La mise à jour automatique.** Elle ne concerne que les paquets qui ne sont ni utilisés,
ni épinglés (`brew pin`), ni ignorés :

- les formules avec `brew upgrade --formula --yes`, et
  `HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1` pour qu'un paquet utilisé ne soit pas mis à
  jour en tant que dépendant d'un autre. Les formules liées à un paquet qui garde sa version
  attendent avec lui (voir plus bas) ;
- les casks un par un, avec `brew upgrade --cask --yes --greedy`. Un cask qui demande le
  mot de passe administrateur n'est mis à jour que si vous l'avez donné il y a moins de
  15 minutes. Sinon, il attend, et aucune fenêtre ne s'ouvre ;
- jamais pendant que le Mac est en veille. Une mise à jour qui échoue est retentée au bout
  de 6 heures, ou de 15 minutes si le téléchargement a été coupé.

**Attendre avant de mettre à jour une app.** Il arrive que des pirates glissent un
logiciel malveillant dans une mise à jour. Cette version infectée est souvent repérée et
retirée en quelques jours. Dans les réglages, vous pouvez demander à Brasseur d'attendre
24 heures ou 3 jours après la sortie d'une version. En contrepartie, les corrections de
sécurité urgentes arrivent plus tard, elles aussi. Pour ne pas attendre, cliquez sur
**Mettre à jour maintenant** à côté de l'app.

- Le délai compte depuis la sortie de la version, pas depuis le moment où Brasseur la
  trouve. La date vient de l'historique public du cask, sur GitHub, ou de l'historique du
  tap, déjà sur votre Mac.
- Chaque nouvelle version attend à son tour. Si les versions d'une app s'enchaînent sans
  qu'aucune n'arrive au bout du délai, Brasseur installe la dernière après 7 jours.
- Les formules n'attendent jamais : c'est là que les corrections urgentes comptent le
  plus, et Homebrew relit et compile lui-même celles de son dépôt officiel.
- Ce délai n'est pas une garantie : une version infectée peut passer inaperçue plus
  longtemps, et une app qui se met à jour elle-même (Chrome, Slack…) peut le faire sans
  attendre Brasseur.

**Préparer les téléchargements.** Avec l'option **Télécharger en avance avant
l'installation, quand c'est possible**, Brasseur télécharge les mises à jour avec
`brew fetch`, sans les installer :

- sans délai, dès qu'une mise à jour est trouvée ; avec un délai, dans les 15 dernières
  minutes de l'attente, pour qu'une version infectée ait eu le temps d'être repérée ;
- pendant une mise à jour automatique, l'app suivante se télécharge pendant que la
  précédente s'installe ;
- une app ouverte, ou qui demande le mot de passe administrateur, a déjà son fichier :
  quand vous la fermez ou donnez le mot de passe, l'installation commence sans attendre le
  téléchargement ;
- un seul téléchargement à la fois, en priorité basse, et jamais pendant une autre
  commande brew qu'une mise à jour. Un téléchargement interrompu reprend là où il
  s'était arrêté.

**Mettre à jour ensemble les formules liées.** Si node est utilisé, mettre à jour seulement
simdjson, une de ses bibliothèques, pourrait l'empêcher de démarrer la fois suivante. Quand
une formule en retard garde sa version (utilisée, ignorée ou épinglée), Brasseur fait donc
attendre :

- ses dépendances en retard, sauf si Homebrew indique, par leur numéro de compatibilité,
  que la nouvelle version peut remplacer l'ancienne. Sans numéro, elles attendent ;
- les formules en retard qui dépendent d'une formule en attente, puis leurs propres
  dépendances, et ainsi de suite.

La table et le journal disent quelle formule elles attendent. Leurs fichiers sont téléchargés
en avance, et tout se met à jour ensemble dès que c'est possible. Si vous mettez l'une d'elles
à jour vous-même, Brasseur vous dit d'abord ce qu'elle risque de casser.

**Protéger les programmes qui tournent.** Les formules utilisées, et leurs dépendances,
gardent leur ancienne version sur le disque : elles sont passées à
`HOMEBREW_NO_CLEANUP_FORMULAE`, si bien que ni la mise à jour ni le `brew cleanup` de
chaque semaine ne suppriment les fichiers dont elles se servent.

**Tout mettre à jour.** Brasseur demande aux apps ouvertes de se fermer, comme avec ⌘Q.
Si l'une d'elles ne se ferme pas (à cause d'une fenêtre de confirmation, par exemple), sa
mise à jour est annulée. Une fois à jour, les apps sont relancées en arrière-plan, et les
services que vous avez démarrés sont redémarrés avec `brew services restart`. Un service
démarré avec `sudo` est à redémarrer vous-même : le journal donne la commande exacte.

**Le mot de passe administrateur.** Brasseur sait d'avance quels casks le demandent : ceux
qui installent un `.pkg` ou qui touchent au système en se désinstallant. Un cask qui le
demande quand même est noté pour les fois suivantes. Brasseur demande le mot de passe quand
vous cliquez, le vérifie tout de suite avec `sudo`, puis le donne à brew par
`SUDO_ASKPASS`.

- Il le garde en mémoire 15 minutes après la saisie. Pendant ce temps, rien ne le
  redemande, et la mise à jour automatique s'en sert.
- Avec Touch ID, tapez-le une première fois en laissant cochée la case **Utiliser Touch ID
  les prochaines fois**. Ensuite, la même fenêtre accepte votre empreinte, ou le mot de
  passe si vous préférez le taper.
- Pour Touch ID, le mot de passe est rangé dans `~/Library/Application Support/Brasseur`,
  chiffré par une clé de la Secure Enclave du Mac. Cette clé ne sert qu'après votre
  empreinte ou le mot de passe du Mac. Si vos empreintes ou votre mot de passe changent,
  Brasseur le redemande. Pour l'effacer, décochez **Utiliser Touch ID** dans la fenêtre du
  mot de passe.

**Confier une app à Homebrew.** Brasseur compare les apps de `/Applications` et de
`~/Applications` à la liste publique des casks (`formulae.brew.sh`, téléchargée au plus
une fois par jour). Une app est proposée si son nom et son identifiant correspondent à un
cask. Les apps de l'App Store et celles qui passent par un `.pkg` sont laissées de côté.
Une app à jour ou plus récente est rattachée avec `brew install --cask --adopt`. Une app
en retard est remplacée avec `--force` : selon l'app, `--adopt` échouerait ou la
laisserait à son ancienne version. Une copie de l'app est gardée pendant l'opération, et
remise en place si Homebrew l'a retirée sans installer la nouvelle.

**Exporter et importer la liste d'apps.** Les deux commandes sont dans le menu **Fichier**.
La liste est un Brewfile, créé avec `brew bundle dump`, que `brew bundle` sait lire aussi.
Un Brewfile est un programme : Brasseur ne l'exécute pas, il y lit seulement les noms des
apps et des formules, puis affiche celles qui manquent. Rien n'est installé avant votre
accord. Les paquets des taps tiers, que Homebrew ne vérifie pas, ne sont pas cochés
d'avance. Ceux que vous choisissez sont installés un par un avec `brew install`, et un
échec n'arrête pas les suivants. Les apps de l'App Store et les extensions VS Code sont
ignorées.

**Gérer les services.** Brasseur lit vos services avec `brew services info --all --json`, et
leurs ports avec `netstat`, y compris ceux des programmes qu'un service lance.
**Démarrer** lance un service pour cette session seulement (`brew services run`), sauf s'il
est réglé pour se lancer à l'ouverture de session. **Arrêter** garde ce réglage
(`brew services stop --keep`). La case **Lancer à l'ouverture de session** ajoute ou retire
le fichier du service dans `~/Library/LaunchAgents`, avec `brew services start` ou
`brew services stop`. Homebrew ne le fait que pour un service arrêté : changer ce réglage
redémarre donc un service qui tourne. Un service lancé avec `sudo` démarre avec le Mac, et
`brew services` ne le voit pas sans `sudo` : Brasseur le lit avec `launchctl`, et demande
le mot de passe administrateur au moment du clic. Dans la barre des menus, le menu
**Services** reste ouvert après une action : on peut arrêter un service, puis l'empêcher de
se lancer à l'ouverture de session, sans rouvrir le menu.

**Rester en arrière-plan.** Les commandes lancées en fond tournent en priorité basse
avec `taskpolicy`, et avec `HOMEBREW_DOWNLOAD_CONCURRENCY=1`. Tout ce qui modifie brew
passe par une seule file. **Arrêter** (⌘.) interrompt l'opération en cours et vide la
file.

**Se mettre à jour lui-même.** Installé avec Homebrew, Brasseur se met à jour en dernier :
quand il n'y a plus rien d'autre à mettre à jour et qu'aucune de ses fenêtres n'est
ouverte, il se ferme, lance `brew upgrade`, puis se relance.

**Voir ce qui s'est passé.** La section **Journal** de la fenêtre affiche la sortie de
chaque commande brew, en direct. En cas d'échec, un bandeau y mène.

**Depuis le Terminal, ou avec Claude.** La commande `brasseur` fait ce que fait l'app :
`brasseur status` dit ce qui attend, `brasseur upgrade --all` met à jour ce qui n'est pas
utilisé, et `install`, `uninstall`, `services`, `handover` et les autres font le reste
(`brasseur help` les liste toutes). Elle ne lance pas brew elle-même : elle confie le
travail à Brasseur, qu'elle ouvre s'il ne l'est pas. Les règles restent donc les mêmes :
délai avant mise à jour, apps ignorées, apps utilisées laissées de côté, une seule
opération à la fois, et tout s'affiche dans le journal. Quand il faut le mot de passe
administrateur, Brasseur le demande dans sa fenêtre, comme depuis l'app. `brasseur mcp`
lance un serveur MCP : Claude, ou un autre assistant, peut alors gérer vos apps de la même
façon.

```sh
claude mcp add brasseur -- brasseur mcp
```

Installé avec Homebrew, Brasseur ajoute la commande `brasseur`. Installé à la main, elle se
trouve dans l'app : `Brasseur.app/Contents/MacOS/Brasseur`.

## Installer

Il faut macOS 15 ou plus, sur un Mac Apple silicon, et [Homebrew](https://brew.sh). Les
Mac Intel ne sont pas pris en charge pour l'instant.

```sh
brew install dorianbayart/tap/brasseur
```

Vous pouvez aussi l'installer à la main : téléchargez `Brasseur-<version>.zip` depuis la
[dernière version](https://github.com/dorianbayart/brasseur/releases/latest),
décompressez-le et placez `Brasseur.app` dans `~/Applications` ou `/Applications`.
Installé de cette façon, il ne se met pas à jour tout seul.

Brasseur est signé avec son propre certificat, mais pas notarisé par Apple : il faudrait pour
cela un compte développeur Apple payant. Avec Homebrew, le téléchargement est vérifié
avec le SHA-256 du cask, et l'app s'ouvre directement. Si vous l'avez téléchargée à la
main, macOS la bloque la première fois que vous l'ouvrez : cliquez sur
**Terminé** dans l'avertissement, ouvrez **Réglages Système › Confidentialité et
sécurité**, cliquez sur **Ouvrir quand même** à côté de Brasseur, puis confirmez. Vous
pouvez aussi retirer la quarantaine dans le terminal (changez le chemin si vous avez mis
l'app dans `/Applications`) :

```sh
xattr -dr com.apple.quarantine ~/Applications/Brasseur.app
```

Si vous préférez ne pas faire confiance à un binaire,
[construisez-le depuis les sources](CONTRIBUTING.md#build) avec les Command Line Tools.

Pour le désinstaller, avec ses réglages :

```sh
brew uninstall --zap brasseur
```

## Brasseur et les autres

TopOff, AutoBrew, homebrew-autoupdate et BrewUI aident aussi à garder Homebrew à jour.
Parmi eux, Brasseur est le seul à ne pas toucher aux apps, aux outils et aux services
utilisés, et à redémarrer les services mis à jour. Les autres ont leurs points forts : la
notarisation, un historique des mises à jour, les Mac Intel, ou aucune app à laisser
ouverte. [Le comparatif complet](https://brasseur.0xdba.dev/fr/comparatif/) dit ce que
chacun fait de mieux.

## Guides Homebrew

Des guides courts sur le site, avec les commandes exactes :

- [Mettre à jour Homebrew automatiquement sur Mac](https://brasseur.0xdba.dev/fr/guides/mettre-a-jour-homebrew-automatiquement/)
- [`brew update` ou `brew upgrade` : quelle différence ?](https://brasseur.0xdba.dev/fr/guides/brew-update-ou-brew-upgrade/)
- [`brew upgrade --greedy` : mettre à jour Chrome, Slack et VS Code](https://brasseur.0xdba.dev/fr/guides/brew-upgrade-greedy/)
- [Redémarrer un service brew après une mise à jour](https://brasseur.0xdba.dev/fr/guides/redemarrer-les-services-brew/)
- [Gérer les services brew : ports, démarrage, arrêt et lancement à l'ouverture de session](https://brasseur.0xdba.dev/fr/guides/gerer-les-services-brew/)
- [`brew install --adopt` : gérer une app déjà installée avec Homebrew](https://brasseur.0xdba.dev/fr/guides/brew-install-adopt/)
- [Brewfile : réinstaller ses apps sur un nouveau Mac](https://brasseur.0xdba.dev/fr/guides/installer-ses-apps-sur-un-nouveau-mac/)

## Signaler un bug

[Ouvrez une issue](https://github.com/dorianbayart/brasseur/issues) avec :

- vos versions de Brasseur et de macOS ;
- les lignes du **Journal** autour de l'erreur ;
- ce qu'affiche `/Applications/Brasseur.app/Contents/MacOS/Brasseur --selftest`, qui lit
  l'état de brew sans ouvrir de fenêtre (commencez le chemin par `~/Applications` si l'app
  s'y trouve).

## Contribuer

Brasseur est écrit en Swift et SwiftUI, et se construit avec les seuls Command Line Tools
(pas besoin de Xcode) :

```sh
./scripts/build.sh install   # construit build/Brasseur.app, le copie dans ~/Applications et le relance
```

[CONTRIBUTING.md](CONTRIBUTING.md) (en anglais) présente l'organisation du code, les
traductions et la publication d'une version.

## Soutenir Brasseur

Si Brasseur vous évite quelques commandes, **ajoutez une étoile au dépôt** : c'est ce qui
aide d'autres utilisateurs de Mac à le trouver. Pour soutenir son développement :
[GitHub Sponsors](https://github.com/sponsors/dorianbayart) ·
[Ko-fi](https://ko-fi.com/0xdba) · [Liberapay](https://liberapay.com/0xdba).

## Licence

Copyright © 2026 Dorian Bayart.

Brasseur est un logiciel libre, publié sous la licence
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

Vous pouvez l'utiliser, l'étudier, le modifier et le redistribuer. En échange, toute
version modifiée que vous distribuez, ou que vous faites utiliser à d'autres à travers
un réseau, doit être publiée sous la même licence, avec son code source complet.
Personne ne peut donc reprendre Brasseur dans un produit fermé.

Brasseur n'est pas lié au projet Homebrew.
