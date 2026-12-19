+++
order = 8
slug = "gerer-les-services-brew"
short = "Gérer les services brew"
title = "Services brew : voir ce qui tourne, ses ports, et ce qui se lance à l'ouverture de session"
h1 = "Comment gérer les services brew sur un Mac"
description = "Lister vos services Homebrew, trouver le port de chacun, en démarrer un sans le lancer à l'ouverture de session, ou l'empêcher de se lancer : avec une app de la barre des menus ou les commandes brew services."
summary = "Lister vos services Homebrew, trouver leurs ports, et choisir ceux qui se lancent à l'ouverture de session."
published = 2026-12-19
updated = 2026-12-19
+++
## Qu'est-ce qu'un service brew

Certaines formules installent un programme fait pour tourner en arrière-plan : une base de données comme PostgreSQL ou Redis, un serveur web comme nginx, un outil de synchronisation comme Syncthing. Homebrew les appelle des services, et les fait démarrer par macOS, tout de suite ou à chaque ouverture de session.

## Le plus simple : Brasseur

[Brasseur](/fr/) est une app gratuite, dans la barre des menus, qui garde à jour tout ce que vous avez installé avec Homebrew. Sa section **Services** liste tous les services brew : s'ils tournent, les ports sur lesquels ils attendent des connexions, et s'ils se lancent à l'ouverture de session. Il faut macOS 15 ou plus, sur un Mac Apple silicon.

```sh
brew install dorianbayart/tap/brasseur
```

![La section Services de Brasseur : chaque service brew avec son état, ses ports, son lancement à l'ouverture de session, et un bouton Démarrer ou Arrêter](guide-services)

- **Démarrer** et **Arrêter** ne changent pas le lancement à l'ouverture de session.
- La case **Lancer à l'ouverture de session** ne change que ce réglage, et redémarre le service s'il tourne.
- Les mêmes actions sont dans la barre des menus, sous **Services**. Le menu reste ouvert après chacune : arrêtez un service, puis empêchez-le de se lancer à l'ouverture de session, sans rouvrir le menu.
- Un service lancé avec `sudo` est aussi dans la liste. Brasseur demande le mot de passe administrateur au moment du clic.

![Le menu de Brasseur dans la barre des menus, sous-menu Services ouvert : chaque service avec son état et ses ports, et pour syncthing les actions Arrêter, Redémarrer et Lancer à l'ouverture de session](guide-services-menu)

Après une mise à jour, Brasseur [redémarre aussi les services qui tournent](/fr/guides/redemarrer-les-services-brew/), pour qu'ils utilisent la nouvelle version.

## Dans le terminal

### Voir les services qui tournent

```sh
brew services list
```

La colonne **Status** indique `started` pour un service qui tourne, et `none` pour un service arrêté. Un service lancé avec `sudo` y apparaît en `none` : tapez `sudo brew services list` pour le voir.

### Trouver le port d'un service

`brew services` n'affiche pas les ports. Demandez à macOS quels programmes attendent des connexions :

```sh
lsof -nP -iTCP -sTCP:LISTEN
```

Cherchez le nom du service dans la première colonne. Dans la dernière, `127.0.0.1` ou `[::1]` devant le port veut dire que seul ce Mac peut s'y connecter ; `*` veut dire que les autres appareils du réseau le peuvent aussi. Ajoutez `sudo` pour voir les services lancés avec `sudo`.

### Démarrer un service

```sh
brew services start syncthing
```

`start` démarre le service tout de suite et à chaque ouverture de session. Pour le démarrer tout de suite seulement :

```sh
brew services run syncthing
```

### Arrêter un service

```sh
brew services stop syncthing
```

`stop` arrête le service et l'empêche de se lancer à l'ouverture de session. Pour l'arrêter mais le garder à la prochaine ouverture de session :

```sh
brew services stop --keep syncthing
```

### Changer le lancement à l'ouverture de session

Homebrew ne change ce réglage que pour un service arrêté : `brew services start` ne fait rien sur un service qui tourne déjà. Arrêtez-le d'abord.

Pour qu'un service qui tourne se lance à l'ouverture de session :

```sh
brew services stop syncthing
brew services start syncthing
```

Pour qu'il continue de tourner, sans plus se lancer à l'ouverture de session :

```sh
brew services stop syncthing
brew services run syncthing
```
