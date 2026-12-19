+++
order = 1
slug = "mettre-a-jour-homebrew-automatiquement"
short = "Mettre à jour Homebrew automatiquement"
title = "Mettre à jour Homebrew automatiquement sur Mac"
h1 = "Comment mettre à jour Homebrew automatiquement sur Mac"
description = "Homebrew ne met jamais vos paquets à jour tout seul. Comment garder vos apps, formules et casks à jour automatiquement, sans casser ce qui tourne."
summary = "Homebrew ne met jamais rien à jour tout seul. Comment garder tous vos paquets à jour sans y penser, et sans casser ce qui tourne."
published = 2026-12-11
updated = 2026-12-19
+++
## Ce que Homebrew fait tout seul

Homebrew lance `brew update` avant certaines commandes, comme `brew install` ou `brew upgrade`, quand la dernière mise à jour date de plus de 24 heures. Mais il ne met jamais un paquet à jour de lui-même : tant que vous ne lancez pas `brew upgrade`, vos apps et vos formules restent à leur ancienne version.

Pour tout rattraper à la main :

```sh
brew update
brew upgrade
```

## Le plus simple : Brasseur

Brasseur est une app gratuite, dans la barre des menus, qui le fait pour vous. Il cherche les nouvelles versions en arrière-plan, toutes les 4 heures, tous les jours ou tous les 7 jours, au choix, et met à jour chaque paquet dès qu'il peut le faire sans risque.

```sh
brew install dorianbayart/tap/brasseur
```

Ouvrez-le une fois et cochez **Lancer à l'ouverture de session** dans ses réglages. C'est tout. Ensuite :

- Il met à jour les formules et les casks, y compris les apps qui se mettent à jour elles-mêmes (`--greedy`).
- Il attend qu'une app ou un outil en ligne de commande ne soit plus utilisé.
- Il redémarre un service `brew services` après sa mise à jour.
- Il lance `brew cleanup` tous les 7 jours, et se met à jour lui-même.

Il faut macOS 15 ou plus, sur un Mac Apple silicon.

Pour tout mettre à jour sans attendre, cliquez sur **Tout mettre à jour** dans son menu. La chope se remplit, et vous voyez chaque paquet passer à jour.

![Vidéo : dans le menu de Brasseur, un clic sur Tout mettre à jour. La chope se remplit, et chaque paquet passe de « en attente » à « à jour ».](clip-maj)

## Mettre à jour tout de suite, ou attendre un peu ?

Il arrive que des pirates glissent un logiciel malveillant dans la mise à jour d'une app. Cette version infectée est souvent repérée et retirée en quelques jours, mais une mise à jour automatique peut l'installer avant. Attendre protège, mais retarde aussi les corrections de sécurité urgentes. À vous de choisir, avec le réglage **Attendre avant de mettre à jour une app** :

- **Non** (par défaut) : les corrections de sécurité arrivent au plus tôt, mais une version infectée aussi.
- **24 h** ou **3 jours** : chaque nouvelle version attend ce délai après sa sortie. Pour ne pas attendre, cliquez sur **Mettre à jour maintenant**, à côté de l'app.

![Les réglages de Brasseur, onglet Mises à jour : la fréquence des vérifications, et le réglage Attendre avant de mettre à jour une app, sur Non, 24 h ou 3 jours](guide-settings)

Si les versions d'une app s'enchaînent sans qu'aucune n'arrive au bout du délai, Brasseur installe la dernière après 7 jours. Les formules n'attendent jamais : c'est là que les corrections urgentes comptent le plus, et Homebrew relit et compile lui-même celles de son dépôt officiel.

Ce délai n'est pas une garantie : une version infectée peut passer inaperçue plus longtemps, et une app qui se met à jour elle-même (Chrome, Slack…) peut le faire sans attendre Brasseur.

## Pourquoi un brew upgrade programmé ne suffit pas

Une tâche cron, un script launchd ou un outil comme homebrew-autoupdate lance `brew upgrade` à heure fixe, sans regarder ce qui tourne. C'est là que ça casse :

- **Les apps ouvertes :** Homebrew ferme une app ouverte pour la mettre à jour, puis la relance, même en plein travail.
- **Les services :** un service mis à jour fait tourner l'ancienne version tant qu'il n'est pas redémarré. Voir [comment redémarrer les services brew](/fr/guides/redemarrer-les-services-brew/).
- **Les apps qui se mettent à jour elles-mêmes** (Chrome, Slack, VS Code…) : un simple `brew upgrade` peut en laisser certaines de côté. Voir [`brew upgrade --greedy`](/fr/guides/brew-upgrade-greedy/).
- **Le mot de passe administrateur :** certains casks le demandent, en plein milieu d'une mise à jour lancée en fond.

Brasseur s'occupe de chacun de ces points : il attend que les apps et les outils soient fermés, redémarre les services, inclut toutes les apps, et ne demande le mot de passe qu'au moment où vous cliquez.
