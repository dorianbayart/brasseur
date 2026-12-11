+++
order = 3
slug = "brew-upgrade-greedy"
short = "brew upgrade --greedy"
title = "brew upgrade --greedy : mettre à jour Chrome, Slack et VS Code"
h1 = "brew upgrade --greedy : mettre à jour les apps qui se mettent à jour elles-mêmes"
description = "Pourquoi brew upgrade laisse de côté Chrome, Slack, VS Code et les autres apps qui se mettent à jour elles-mêmes, et comment les inclure avec --greedy."
summary = "Pourquoi `brew upgrade` laisse de côté certaines apps comme Chrome ou Slack, et comment les inclure avec `--greedy`."
published = 2026-12-11
updated = 2026-12-11
+++
## Pourquoi brew upgrade laisse certaines apps de côté

Deux sortes de casks sont traitées à part :

- **`auto_updates true` :** l'app se met à jour elle-même, comme Chrome, Slack ou VS Code.
- **`version :latest` :** Homebrew ne suit pas de numéro de version pour l'app.

Depuis Homebrew 5.1, `brew upgrade` met à jour une app `auto_updates` quand il voit que l'app installée est plus ancienne que la version qu'il connaît. Mais certains de ces casks, et tous les casks `version :latest`, demandent toujours `--greedy`. Homebrew le rappelle après `brew upgrade`.

## Voir ce que --greedy ajoute

```sh
brew outdated --greedy
```

## Les mettre à jour

```sh
brew upgrade --greedy
```

Options plus fines :

- `--greedy-auto-updates` n'ajoute que les apps `auto_updates`.
- `--greedy-latest` n'ajoute que les casks `version :latest`.

Pour les inclure à chaque fois, ajoutez cette ligne à la configuration de votre shell (`~/.zshrc`) :

```sh
export HOMEBREW_UPGRADE_GREEDY=1
```

Ou, pour une liste de casks seulement :

```sh
export HOMEBREW_UPGRADE_GREEDY_CASKS="google-chrome slack visual-studio-code"
```

## Les apps ouvertes

Homebrew ferme une app ouverte pour la mettre à jour, puis la relance. Ajoutez `--no-quit` pour la laisser ouverte.

## Avec Brasseur

Brasseur met toujours à jour avec `--greedy` : les apps qui se mettent à jour elles-mêmes restent à jour comme les autres. La mise à jour automatique attend que l'app soit fermée, rien ne se ferme au milieu de votre travail.
