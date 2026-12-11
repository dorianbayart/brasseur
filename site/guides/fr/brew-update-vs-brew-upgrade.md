+++
order = 2
slug = "brew-update-ou-brew-upgrade"
short = "brew update ou brew upgrade"
title = "brew update ou brew upgrade : quelle différence ?"
h1 = "brew update ou brew upgrade : quelle différence ?"
description = "brew update rafraîchit Homebrew et sa liste de paquets, brew upgrade installe les nouvelles versions. Ce que fait chacune, avec brew outdated et brew pin."
summary = "`brew update` rafraîchit la liste des paquets, `brew upgrade` installe les nouvelles versions. Ce que fait chacune, et les commandes qui vont avec."
published = 2026-12-11
updated = 2026-12-11
+++
## En bref

- `brew update` récupère la dernière version de Homebrew et la liste à jour des formules et des casks. Il ne met aucun paquet à jour.
- `brew upgrade` installe les nouvelles versions des paquets en retard.

Pour tout mettre à jour, lancez les deux, dans cet ordre :

```sh
brew update
brew upgrade
```

## brew update

Il met à jour Homebrew lui-même et ce qu'il sait de chaque paquet : versions, dépendances, nouvelles formules et nouveaux casks. Vos paquets installés ne changent pas.

Vous aurez rarement besoin de le lancer à la main : `brew install`, `brew upgrade` et `brew tap` le lancent d'abord quand la dernière mise à jour date de plus de 24 heures.

## brew outdated

Il liste les paquets qui ont une nouvelle version, sans rien changer :

```sh
brew outdated
```

Ajoutez `--greedy` pour voir aussi les apps qui se mettent à jour elles-mêmes.

## brew upgrade

Il met à jour tous les paquets en retard qui ne sont pas épinglés, puis supprime les anciennes versions. On peut aussi choisir un type de paquet, ou un seul paquet :

```sh
brew upgrade --formula
brew upgrade --cask
brew upgrade wget
```

Options utiles :

- `--dry-run` (`-n`) montre ce qui serait mis à jour, sans rien changer.
- `--yes` (`-y`) passe la confirmation que Homebrew demande depuis la version 6.
- `--greedy` inclut les apps qui se mettent à jour elles-mêmes. Voir [`brew upgrade --greedy`](/fr/guides/brew-upgrade-greedy/).

## Garder un paquet à sa version

`brew pin` exclut un paquet de `brew upgrade`, jusqu'à ce que vous lanciez `brew unpin` :

```sh
brew pin postgresql@16
brew unpin postgresql@16
```

## Lancer les deux automatiquement

Brasseur lance `brew update` et `brew outdated` en arrière-plan, puis met à jour chaque paquet dès qu'il n'est plus utilisé. Voir [comment mettre à jour Homebrew automatiquement](/fr/guides/mettre-a-jour-homebrew-automatiquement/).
