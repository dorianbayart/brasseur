+++
order = 7
slug = "homebrew-new-mac-brewfile"
short = "Move to a new Mac"
title = "Brewfile: reinstall your Homebrew apps on a new Mac"
h1 = "How to reinstall your apps on a new Mac with Homebrew"
description = "Export the list of your Homebrew apps, then install them all at once on a new Mac: with Brasseur, or with brew bundle and a Brewfile."
summary = "How to export the list of your Homebrew apps, then install them all at once on another Mac, with Brasseur or with `brew bundle`."
published = 2026-12-17
updated = 2026-12-17
+++
## What Homebrew can reinstall

Homebrew can write the list of the apps and formulae it installed to a file called a Brewfile. On another Mac, it reads that list and installs the latest version of whatever is missing.

Your documents and settings aren't in it. To bring those too, use Migration Assistant on macOS, or copy them yourself.

## The easy way: Brasseur

[Brasseur](/) is a free menu bar app that keeps everything you installed with Homebrew up to date. It can also export the list of your apps, then import it on another Mac. It needs macOS 15 or later on an Apple silicon Mac.

```sh
brew install dorianbayart/tap/brasseur
```

### 1. Export the list on the first Mac

Open Brasseur and choose **File › Export App List…**, then save the file to iCloud Drive or a USB drive. You can also send it with AirDrop.

Apps installed without Homebrew aren't on the list. If Brasseur found any, it tells you how many: [adopt them first](/guides/brew-install-adopt/) to add them.

### 2. Import it on the other Mac

[Install Homebrew](/guides/macupdater-alternative/#1-install-homebrew), then Brasseur with the command above. Open Brasseur, choose **File › Import App List…**, then select the file.

Brasseur shows what's missing on this Mac. Deselect what you don't want, then click **Install**. If one installation fails, the others carry on.

- **“third-party tap”:** Homebrew doesn't review these apps. They aren't selected for you: pick only the ones you know.
- **“admin”:** installing it asks for the administrator password.
- **“to adopt”:** the app is already on this Mac, installed without Homebrew. Adopt it from the **To Adopt** section.

## In the terminal

### 1. Create the Brewfile

On the first Mac:

```sh
brew bundle dump
```

Homebrew creates a file named `Brewfile` in the current folder: your home folder, if you've just opened Terminal. Dependencies aren't listed, because Homebrew reinstalls them along with the formulae that need them.

The file also covers other items, like VS Code extensions. To keep only apps, formulae and their taps:

```sh
brew bundle dump --tap --formula --cask
```

### 2. Install everything on the other Mac

Install Homebrew, copy the `Brewfile` to your home folder, open Terminal, then run:

```sh
brew bundle install
```

To check that nothing is missing:

```sh
brew bundle check --verbose
```

## Watch out with brew bundle

- **“Brewfile already exists”:** `brew bundle dump` doesn't replace an existing file. Add `--force` to overwrite it.
- **It also upgrades what's already installed.** To install only what's missing, add `--no-upgrade`.
- **`brew bundle cleanup` uninstalls** everything that isn't in the Brewfile. Read the list carefully before you confirm.
- **A Brewfile is a program:** `brew bundle` runs what's inside. Don't use one from a stranger without reading it. Brasseur only reads the names of the apps and formulae in it, and runs nothing.

## App Store apps

They don't come from Homebrew, and Brasseur leaves them out. On the new Mac, open the App Store and click your name at the bottom left to find your purchases.

In the terminal, `brew bundle dump` adds them to the Brewfile if the `mas` tool is installed (`brew install mas`).

## Later, on several Macs

The list doesn't update itself: an app you add to one Mac later doesn't show up on the other. You need to export a new list. Would you like Brasseur to do that for you? [Tell us on GitHub](https://github.com/dorianbayart/brasseur/discussions/1).

Updates, on the other hand, are automatic: install Brasseur on each Mac, and turn on **Launch at login** in its settings.
