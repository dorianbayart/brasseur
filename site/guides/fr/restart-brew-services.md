+++
order = 4
slug = "redemarrer-les-services-brew"
short = "Redémarrer les services brew"
title = "Redémarrer un service brew après une mise à jour"
h1 = "Comment redémarrer un service brew après une mise à jour"
description = "Après brew upgrade, un service comme PostgreSQL, Redis ou nginx garde l'ancienne version tant qu'il n'est pas redémarré. Les commandes pour le redémarrer."
summary = "Un service mis à jour fait tourner l'ancienne version tant qu'il n'est pas redémarré. Comment le vérifier et le redémarrer avec `brew services`."
published = 2026-12-11
updated = 2026-12-19
+++
## Pourquoi redémarrer

`brew upgrade` installe la nouvelle version d'une formule, mais ne touche pas au programme déjà lancé. Un service démarré avec `brew services`, comme PostgreSQL, Redis ou nginx, continue de faire tourner l'ancienne version tant qu'il n'est pas redémarré.

## Lister vos services

```sh
brew services list
```

La colonne **Status** indique ceux qui sont démarrés.

## Redémarrer un service, ou tous

```sh
brew services restart postgresql@16
```

```sh
brew services restart --all
```

`restart` arrête le service si besoin, puis le relance. Il ne change pas le lancement à l'ouverture de session : un service démarré avec `brew services run` ne se lancera toujours pas. Un service lancé avec `sudo` se redémarre aussi avec `sudo`.

## Après chaque mise à jour

Redémarrez chaque service mis à jour juste après `brew upgrade`. Pour savoir à l'avance lesquels vont l'être :

```sh
brew outdated --formula
```

## Avec Brasseur

Brasseur redémarre un service démarré juste après l'avoir mis à jour. La mise à jour automatique ne touche pas à un service qui tourne : il est mis à jour quand vous cliquez sur **Tout mettre à jour**, ou une fois arrêté.

Sa section **Services** montre aussi les services qui tournent et leurs ports, et permet de les démarrer ou de les arrêter : voir [comment gérer les services brew](/fr/guides/gerer-les-services-brew/).
