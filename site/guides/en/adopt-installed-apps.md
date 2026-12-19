+++
order = 5
slug = "brew-install-adopt"
short = "Manage an installed app"
title = "brew install --adopt: manage an installed app with Homebrew"
h1 = "How to manage an already installed Mac app with Homebrew"
description = "brew upgrade never updates an app you installed without Homebrew. How to hand it over with brew install --cask --adopt or --force, and keep your data."
summary = "How to let Homebrew manage an app you downloaded yourself, with `--adopt` or `--force`, without losing your data."
published = 2026-12-17
updated = 2026-12-19
+++
## Why let Homebrew manage the app

Homebrew only updates the apps it manages. An app you downloaded from a website and dragged to the Applications folder is never updated by `brew upgrade`. Once Homebrew has adopted it, it's updated along with everything else.

Your documents and settings stay where they are: they live in your home folder, not inside the app.

## The easy way: Brasseur

[Brasseur](/) is a free menu bar app that keeps everything you installed with Homebrew up to date. It also finds the apps you installed by hand that are available in Homebrew: they're listed under **To Adopt** in its window.

```sh
brew install dorianbayart/tap/brasseur
```

It needs macOS 15 or later on an Apple silicon Mac.

![The To Adopt section of Brasseur: two apps installed by hand, each with an Adopt button](guide-adopt)

Click **Adopt**: Brasseur picks the right command, keeps a copy of the app while it works, and asks before closing an app that's open. From then on, it updates the app with the rest. A few apps, like VS Code or Spotify, wait for your password at each update.

## In the terminal

### 1. Find the app in Homebrew

With VLC, for example:

```sh
brew search --cask vlc
brew info --cask vlc
```

`brew info` shows the app's website and Homebrew's version. Check that it's really the same app: two different apps can share a name. If the app has several editions, pick yours: for Firefox ESR, for example, it's `firefox@esr`. To see your version, select the app in the Finder and press ⌘I.

### 2. If the app is up to date or newer: --adopt

```sh
brew install --cask --adopt vlc
```

Homebrew keeps your app as it is and manages it from now on. If it's newer than Homebrew's version, Homebrew may refuse: wait until it catches up.

### 3. If the app is outdated: --force

Quit the app, then run:

```sh
brew install --cask --force vlc
```

Homebrew replaces the app with its own version. Don't use `--force` if yours is newer: you'd go back to an older version.

## The catch with --adopt

For an app that updates itself, like VLC, Chrome or Slack, `--adopt` doesn't compare versions. Homebrew records the latest version as installed, even if yours is old. `brew upgrade` then sees nothing to do, even with [`--greedy`](/guides/brew-upgrade-greedy/), until the next version comes out.

If you already adopted an outdated app, quit it, then reinstall it:

```sh
brew reinstall --cask vlc
```

## Common errors

- **“It seems there is already an App at '/Applications/VLC.app'”:** the app is already in the Applications folder. Add `--adopt` or `--force`.
- **“It seems the existing App is different from the one being installed”:** your version isn't Homebrew's. If it's older, use `--force`. If it's newer, wait.
- **“Operation not permitted”:** macOS stops Terminal from changing the app. Allow it in **System Settings › Privacy & Security › App Management**, then try again.
- **The app is in `~/Applications`:** add `--appdir=~/Applications`, or Homebrew installs a second copy in `/Applications`.

## Apps to leave alone

- **App Store apps:** the App Store already updates them.
- **Apps installed from a `.pkg`, like Zoom:** `--adopt` doesn't apply to them. `brew install --cask zoom` runs their installer again, which asks for the administrator password.
