+++
order = 7
slug = "installer-ses-apps-sur-un-nouveau-mac"
short = "Passer à un nouveau Mac"
title = "Brewfile : réinstaller ses apps sur un nouveau Mac"
h1 = "Comment réinstaller vos apps sur un nouveau Mac avec Homebrew"
description = "Exportez la liste de vos apps Homebrew, puis installez-les d'un coup sur un nouveau Mac : avec Brasseur, ou avec brew bundle et un Brewfile."
summary = "Comment exporter la liste de vos apps Homebrew, puis les installer d'un coup sur un autre Mac, avec Brasseur ou avec `brew bundle`."
published = 2026-12-17
updated = 2026-12-17
+++
## Ce que Homebrew peut réinstaller

Homebrew sait écrire dans un fichier, le Brewfile, la liste des apps et des formules qu'il a installées. Sur un autre Mac, il relit cette liste et installe ce qui manque, dans la dernière version.

Vos documents et vos réglages n'y sont pas. Pour les emporter aussi, utilisez l'Assistant migration de macOS, ou copiez-les vous-même.

## Le plus simple : Brasseur

[Brasseur](/fr/) est une app gratuite, dans la barre des menus, qui garde à jour tout ce que vous avez installé avec Homebrew. Il peut aussi exporter la liste de vos apps, puis l'importer sur un autre Mac. Il faut macOS 15 ou plus, sur un Mac Apple silicon.

```sh
brew install dorianbayart/tap/brasseur
```

### 1. Exporter la liste sur le premier Mac

Ouvrez Brasseur et choisissez **Fichier › Exporter la liste d'apps…**, puis enregistrez le fichier dans iCloud Drive ou sur une clé USB. Vous pouvez aussi l'envoyer par AirDrop.

Les apps installées sans Homebrew ne sont pas dans la liste. Si Brasseur en a trouvé, il vous dit combien : [confiez-les d'abord à Homebrew](/fr/guides/brew-install-adopt/) pour les ajouter.

### 2. L'importer sur l'autre Mac

[Installez Homebrew](/fr/guides/remplacer-macupdater/#1-installer-homebrew), puis Brasseur avec la commande ci-dessus. Ouvrez Brasseur, choisissez **Fichier › Importer une liste d'apps…**, puis sélectionnez le fichier.

Brasseur affiche ce qui manque sur ce Mac. Décochez ce que vous ne voulez pas, puis cliquez sur **Installer**. Si l'une des installations échoue, les autres continuent.

- **« dépôt tiers » :** Homebrew ne vérifie pas ces apps. Elles ne sont pas cochées d'avance : choisissez seulement celles que vous connaissez.
- **« admin » :** l'installation demande le mot de passe administrateur.
- **« à confier » :** l'app est déjà sur ce Mac, installée sans Homebrew. Confiez-la depuis la section **À confier**.

## Dans le terminal

### 1. Créer le Brewfile

Sur le premier Mac :

```sh
brew bundle dump
```

Homebrew crée un fichier nommé `Brewfile` dans le dossier où vous êtes : votre dossier personnel, si vous venez d'ouvrir le Terminal. Les dépendances n'y figurent pas, car Homebrew les réinstalle avec les formules qui en ont besoin.

Le fichier contient aussi d'autres éléments, comme les extensions VS Code. Pour n'y mettre que les apps, les formules et leurs dépôts :

```sh
brew bundle dump --tap --formula --cask
```

### 2. Tout installer sur l'autre Mac

Installez Homebrew, copiez le fichier `Brewfile` dans votre dossier personnel, ouvrez le Terminal, puis lancez :

```sh
brew bundle install
```

Pour vérifier qu'il ne manque rien :

```sh
brew bundle check --verbose
```

## Les pièges de brew bundle

- **« Brewfile already exists » :** `brew bundle dump` ne remplace pas un fichier existant. Ajoutez `--force` pour l'écraser.
- **Il met aussi à jour ce qui est déjà installé.** Pour installer seulement ce qui manque, ajoutez `--no-upgrade`.
- **`brew bundle cleanup` désinstalle** tout ce qui n'est pas dans le Brewfile. Lisez bien la liste avant de confirmer.
- **Un Brewfile est un programme :** `brew bundle` exécute ce qu'il contient. N'utilisez pas celui d'un inconnu sans l'avoir lu. Brasseur, lui, y lit seulement les noms des apps et des formules, sans rien exécuter.

## Les apps de l'App Store

Elles ne viennent pas de Homebrew, et Brasseur les laisse de côté. Sur le nouveau Mac, ouvrez l'App Store et cliquez sur votre nom, en bas à gauche, pour retrouver vos achats.

Dans le terminal, `brew bundle dump` les ajoute au Brewfile si l'outil `mas` est installé (`brew install mas`).

## Et ensuite, sur plusieurs Mac

La liste ne se met pas à jour : une app ajoutée plus tard sur un Mac n'arrive pas toute seule sur l'autre. Il faut exporter une nouvelle liste. Aimeriez-vous que Brasseur s'en charge ? [Dites-le sur GitHub](https://github.com/dorianbayart/brasseur/discussions/1) (en anglais).

Les mises à jour, elles, sont automatiques : installez Brasseur sur chaque Mac, et cochez **Lancer à l'ouverture de session** dans ses réglages.
