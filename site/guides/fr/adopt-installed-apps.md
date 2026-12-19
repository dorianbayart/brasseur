+++
order = 5
slug = "brew-install-adopt"
short = "Gérer une app déjà installée"
title = "brew install --adopt : gérer une app déjà installée avec Homebrew"
h1 = "Comment gérer avec Homebrew une app déjà installée sur votre Mac"
description = "Une app installée sans Homebrew n'est jamais mise à jour par brew upgrade. Comment la lui confier avec brew install --adopt ou --force, sans rien perdre."
summary = "Comment faire gérer par Homebrew une app téléchargée à la main, avec `--adopt` ou `--force`, sans perdre vos données."
published = 2026-12-17
updated = 2026-12-19
+++
## Pourquoi confier une app à Homebrew

Homebrew ne met à jour que les apps qu'il gère. Une app téléchargée sur un site, puis glissée dans le dossier Applications, n'est jamais mise à jour par `brew upgrade`. Une fois confiée à Homebrew, elle est mise à jour avec les autres.

Vos documents et vos réglages restent en place : ils sont rangés dans votre dossier personnel, pas dans l'app.

## Le plus simple : Brasseur

[Brasseur](/fr/) est une app gratuite, dans la barre des menus, qui garde à jour tout ce que vous avez installé avec Homebrew. Il repère aussi les apps installées à la main qui existent dans Homebrew : elles apparaissent dans la section **À confier** de sa fenêtre.

```sh
brew install dorianbayart/tap/brasseur
```

Il faut macOS 15 ou plus, sur un Mac Apple silicon.

![La section À confier de Brasseur : deux apps installées à la main, chacune avec un bouton Confier](guide-adopt)

Cliquez sur **Confier** : Brasseur choisit la bonne commande, garde une copie de l'app pendant l'opération, et demande votre accord avant de fermer une app ouverte. Ensuite, l'app est mise à jour avec les autres. Quelques apps, comme VS Code ou Spotify, attendent votre mot de passe à chaque mise à jour.

## Dans le terminal

### 1. Trouver l'app dans Homebrew

Avec VLC, par exemple :

```sh
brew search --cask vlc
brew info --cask vlc
```

`brew info` donne le site de l'app et la version de Homebrew. Vérifiez que c'est bien la même app : deux apps différentes peuvent porter le même nom. Si l'app a plusieurs éditions, prenez la vôtre : pour Firefox ESR, par exemple, c'est `firefox@esr`. Pour voir votre version, sélectionnez l'app dans le Finder, puis faites ⌘I.

### 2. Si l'app est à jour ou plus récente : --adopt

```sh
brew install --cask --adopt vlc
```

Homebrew garde votre app telle quelle et la gère à partir de maintenant. Si elle est plus récente que la version de Homebrew, il peut refuser : attendez alors qu'il l'ait rattrapée.

### 3. Si l'app est en retard : --force

Quittez l'app, puis lancez :

```sh
brew install --cask --force vlc
```

Homebrew remplace l'app par sa version. N'utilisez pas `--force` si la vôtre est plus récente : vous reviendriez en arrière.

## Le piège de --adopt

Pour une app qui se met à jour elle-même, comme VLC, Chrome ou Slack, `--adopt` ne compare pas les versions. Homebrew note la dernière version comme installée, même si la vôtre est ancienne. `brew upgrade` ne voit alors rien à faire, même avec [`--greedy`](/fr/guides/brew-upgrade-greedy/), jusqu'à la sortie de la version suivante.

Si vous avez déjà confié une app en retard avec `--adopt`, quittez-la, puis réinstallez-la :

```sh
brew reinstall --cask vlc
```

## Les erreurs courantes

- **« It seems there is already an App at '/Applications/VLC.app' » :** l'app est déjà dans le dossier Applications. Ajoutez `--adopt` ou `--force`.
- **« It seems the existing App is different from the one being installed » :** votre version n'est pas celle de Homebrew. Si elle est plus ancienne, utilisez `--force`. Si elle est plus récente, attendez.
- **« Operation not permitted » :** macOS empêche le Terminal de modifier l'app. Autorisez-le dans **Réglages Système › Confidentialité et sécurité › Gestion des apps**, puis recommencez.
- **L'app est dans `~/Applications` :** ajoutez `--appdir=~/Applications`, sinon Homebrew en installe une deuxième dans `/Applications`.

## Les apps à laisser de côté

- **Les apps de l'App Store :** l'App Store les met déjà à jour.
- **Les apps installées par un `.pkg`, comme Zoom :** `--adopt` ne s'y applique pas. `brew install --cask zoom` relance leur installeur, qui demande le mot de passe administrateur.
