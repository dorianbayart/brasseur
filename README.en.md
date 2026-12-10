<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Brasseur icon">
</p>

<h1 align="center">Brasseur</h1>

<p align="center"><a href="README.md">Français</a></p>

<p align="center">
  <strong>Homebrew on autopilot</strong><br>
  Homebrew manages your packages. Brasseur manages Homebrew. This menu bar app keeps
  everything up to date for you, without a single command.
</p>

<p align="center">
  <a href="https://github.com/dorianbayart/brasseur/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/dorianbayart/brasseur?label=download&color=DB7319"></a>
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-555">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-555">
  <a href="LICENSE"><img alt="AGPL-3.0 license" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
</p>

<p align="center">
  <img src="docs/images/en/hero.jpg" alt="Brasseur, Homebrew on autopilot: the updates window and the menu bar menu">
</p>

```sh
brew install --cask dorianbayart/tap/brasseur
```

## Why Brasseur

With Homebrew, every update is done by hand, in the terminal. You have to know that
`brew update` doesn't actually update anything, that apps are upgraded with `--cask`, and
that some of them only show up with `--greedy`. After a service is upgraded, you still
have to restart it with `brew services restart`: one more command to remember and type.
And you have to remember to do all of this regularly. So you forget, and your packages
fall behind.

With Brasseur, you install the app and that's it. It checks for new versions, installs
updates on its own in the background, and cleans up from time to time. It even updates
itself. Nothing to type, nothing to remember.

It also pays attention to what's running on your Mac:

- an open app is quit cleanly, updated, then relaunched;
- a program that's in use is never updated from under you;
- an upgraded brew service is restarted.

## Updates

<img src="docs/images/en/updates.png" alt="List of available updates">

Apps first, then formulae, then dependencies. Upgrade one package, the selection,
everything, or **everything except packages in use**. Each package carries badges that
show its state: `in use`, `service`, `admin`, `pinned`, `ignored`, `deprecated`…

A package is "in use" when one of its executables is running (real path under
`Cellar/`, `Caskroom/` or inside its `.app`) or when its brew service is started.

## In the menu bar

<img src="docs/images/en/menu.png" width="440" align="right" alt="Brasseur's menu in the menu bar">

The icon shows how many updates are pending.

- **Click** to open the menu: the list of updates, "Upgrade All", "Check for Updates",
  settings.
- **Double-click** to open the window.

Optional: a badge on the Dock icon and a notification when new versions come out.

Closing the window doesn't quit the app: Brasseur stays in the menu bar.

<br clear="right">

## Installed packages

<img src="docs/images/en/installed.png" alt="List of installed packages">

Every package with its version and size, filtered by type (formulae, casks) or by state
(in use). Dependencies are hidden by default. Select a package to see its details; you
can uninstall it from there (with an optional `--zap` for casks).

## Search and install

<img src="docs/images/en/search.png" alt="Searching for a package, with its details">

Search by name and description, sorted by relevance, then alphabetically. The details
show the version, website, dependencies and caveats. If a package is deprecated or
disabled in Homebrew, they explain why and what to use instead. One-click install.

## Settings

<img src="docs/images/en/settings.png" width="440" align="right" alt="Brasseur settings">

- **Automatic checks**: `brew update` at an interval you choose. Paused while offline,
  run again when the network comes back and after sleep, retried 15 min after a failure.
- **Automatic upgrade**: anything that isn't in use, ignored, pinned or protected by the
  administrator password upgrades itself, but never while the Mac is asleep. A failure is
  retried after 6 h, or after 15 min if the download was cut off.
- **Open apps**: quit and relaunch them, or leave them alone.
- **Services**: restart the ones that were upgraded.
- **Application**: Dock icon, window at launch, and launch at login.

<br clear="right">

## And also

- **Administrator password**: apps that need it (installed from a `.pkg`) are never
  upgraded automatically. The password is asked for when you click, then forgotten once
  the operation is done.
- **Ignore a package** (right-click): it's left out of bulk upgrades.
- **Maintenance**: `brew cleanup` every 7 days, in the background. The Brew menu also
  offers cleanup, `brew autoremove` and `brew doctor`.
- **Log**: the live output of every brew command. When something fails, a banner takes
  you to the log.
- **One operation at a time**: everything that changes brew goes through a queue, in
  order. "Stop" (⌘.) interrupts the current operation and empties the queue.
- **Language**: English or French, following the system language.

### Light in the background

- Background commands run at low priority (`taskpolicy`), and brew downloads one file at
  a time.
- If an app's disk image is busy during its upgrade, Brasseur tries again once, 20 s
  later.
- A network share that stops responding blocks Spotlight searches, and therefore brew.
  After 10 s, Brasseur stops the stuck search and tells you which shares are at fault.

## Install

You need macOS 15 or later on an Apple silicon Mac, and [Homebrew](https://brew.sh).

```sh
brew install --cask dorianbayart/tap/brasseur
```

Brasseur then keeps itself up to date: when there's nothing else left to upgrade and none
of its windows are open, it quits, upgrades itself and relaunches.

Without Homebrew, you can also download `Brasseur-<version>.zip` from the
[Releases](https://github.com/dorianbayart/brasseur/releases/latest) and put `Brasseur.app`
in `~/Applications` or `/Applications`. In that case, it doesn't update itself.

The app isn't signed with an Apple developer account. Installed with Homebrew, it opens
right away. Downloaded by hand, macOS blocks it on first launch: to allow it, open System
Settings › Privacy & Security › "Open Anyway", or remove the quarantine:

```sh
xattr -dr com.apple.quarantine ~/Applications/Brasseur.app
```

## Build

Only the Command Line Tools are needed (not Xcode). Requires macOS 15 or later.

```sh
./scripts/build.sh           # builds build/Brasseur.app
./scripts/build.sh install   # copies it to ~/Applications and relaunches
```

Headless diagnostics: `~/Applications/Brasseur.app/Contents/MacOS/Brasseur --selftest`.

## Release a version

Push a `v*` tag: GitHub CI builds the app and publishes a release with the zip. Within the
hour, the [dorianbayart/homebrew-tap](https://github.com/dorianbayart/homebrew-tap) tap
moves to the new version, and Brasseur installs made with Homebrew update themselves.

```sh
git tag v1.0.1 && git push origin v1.0.1
```

CI keeps only the last 3 releases (tags stay). It keeps no GitHub Actions artifacts or
caches, so the storage quota doesn't fill up. Run by hand (Actions tab), it only checks
that the app builds.

## License

Copyright © 2026 Dorian Bayart.

Brasseur is free software, released under the
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

You can use, study, modify and redistribute it. In return, any modified version you
distribute, or let others use over a network, must be published under the same license,
with its complete source code. So nobody can turn Brasseur into a closed product.

Brasseur is not affiliated with the Homebrew project.
