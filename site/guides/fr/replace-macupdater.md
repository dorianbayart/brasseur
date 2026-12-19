+++
order = 6
slug = "remplacer-macupdater"
short = "Remplacer MacUpdater"
title = "Remplacer MacUpdater : garder ses apps à jour sur Mac"
h1 = "MacUpdater n'est plus maintenu : comment le remplacer"
description = "MacUpdater n'est plus maintenu depuis le 1er janvier 2026. Comment le remplacer par Brasseur, gratuit et libre, et que faire des autres apps."
summary = "Brasseur, une app gratuite et libre, met vos apps à jour toute seule. Comment l'installer, et que faire des apps qu'elle ne met pas à jour."
published = 2026-12-17
updated = 2026-12-19
+++
## En bref

[Brasseur](/fr/) peut remplacer MacUpdater pour beaucoup d'apps. Depuis la barre des menus, il met à jour tout seul celles qui sont présentes dans Homebrew, un catalogue gratuit de plusieurs milliers d'apps. Il ne s'occupe pas de tout : voir [les apps qu'il ne met pas à jour](#les-apps-que-brasseur-ne-met-pas-a-jour).

Il faut un Mac Apple silicon avec macOS 15 ou plus. Pour un Mac Intel ou macOS 14, [notre comparatif](/fr/comparatif/) présente d'autres outils.

MacUpdater n'est plus développé depuis le 1er janvier 2026. Sa dernière version, la 3.5, est gratuite et s'ouvre toujours, mais [d'après son éditeur](https://www.corecode.io/macupdater/faq.html) :

- Elle n'a plus de support, et peut proposer une version bêta par erreur.
- Elle sait mettre à jour environ 3 500 apps, contre 7 000 avant, et ce nombre va encore baisser.
- Pour les autres apps, elle signale seulement les nouvelles versions, et son serveur doit être arrêté après 2026.

## Passer à Brasseur

### 1. Installer Homebrew

Homebrew télécharge et installe des apps : les mêmes que sur le site de leur développeur. Brasseur s'en sert pour les mettre à jour à votre place. Si vous avez déjà Homebrew, passez à l'étape 2.

Appuyez sur ⌘ Espace, tapez **Terminal**, puis appuyez sur Entrée. Collez cette commande dans la fenêtre, puis appuyez sur Entrée :

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

C'est la commande officielle de [brew.sh](https://brew.sh). Elle demande votre mot de passe, et il faut un compte administrateur. Rien ne s'affiche pendant que vous le tapez, c'est normal. Appuyez ensuite sur Entrée pour confirmer.

L'installation peut prendre plusieurs minutes. À la fin, vous pouvez ignorer les commandes affichées sous « Next steps ».

### 2. Installer Brasseur

Ouvrez une nouvelle fenêtre du Terminal avec ⌘N, puis lancez :

```sh
brew install dorianbayart/tap/brasseur
```

Homebrew demande une confirmation, car Brasseur n'est pas dans son catalogue officiel. Appuyez sur la touche **y** (oui) à chaque question. Ensuite, vous n'aurez plus besoin du Terminal.

### 3. Confier vos apps à Homebrew

Ouvrez Brasseur, dans le dossier Applications. La section **À confier** liste les apps que vous avez installées vous-même et que Homebrew connaît. Cliquez sur **Confier** à côté d'une app, ou sur **Tout confier**.

![La section À confier de Brasseur : deux apps installées à la main, chacune avec un bouton Confier](guide-adopt)

L'app reste dans le dossier Applications, avec vos données et vos réglages. Si elle est en retard, elle passe tout de suite à la dernière version.

Pour les détails, voir [comment gérer une app déjà installée](/fr/guides/brew-install-adopt/).

### 4. Laisser faire Brasseur

Dans les réglages de Brasseur, cochez **Lancer à l'ouverture de session**. Il cherche les nouvelles versions en arrière-plan, et attend qu'une app soit fermée pour la mettre à jour.

## Vous gardez le contrôle

- **Vous choisissez les apps :** une app que vous ne confiez pas reste comme elle est. Pour la retirer de la liste, faites un clic droit dessus, puis **Ne plus proposer**.
- **Vous pouvez choisir le moment :** dans les réglages, décochez **Mettre à jour automatiquement les paquets non utilisés**. C'est alors vous qui lancez les mises à jour.
- **Le mot de passe administrateur** n'est demandé que si vous cliquez, et il n'est jamais enregistré. Quelques apps, comme VS Code ou Spotify, attendent donc votre clic à chaque mise à jour.
- **Pas d'autorisation à donner d'avance :** si macOS empêche Brasseur de modifier une app que vous confiez, il vous dit laquelle et propose d'ouvrir le réglage **Gestion des apps**.
- **Vous pouvez arrêter :** si vous désinstallez Brasseur, vos apps restent en place. Vous les mettez alors à jour vous-même, comme avant.

## Les apps que Brasseur ne met pas à jour

- **Les apps de l'App Store :** l'App Store s'en occupe.
- **Les autres apps absentes de la section À confier, comme Zoom :** Homebrew ne les connaît pas, ou elles ont leur propre programme d'installation (un fichier `.pkg`). Cherchez **Rechercher les mises à jour** dans le menu de l'app, ou téléchargez la nouvelle version sur son site.

## Enlever MacUpdater

Rien ne presse : les deux apps peuvent rester installées ensemble. Pour enlever MacUpdater, désactivez-le dans **Réglages Système › Général › Ouverture et extensions** s'il y figure. Quittez-le, puis mettez-le à la corbeille.
