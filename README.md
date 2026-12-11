<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Brasseur app icon">
</p>

<h1 align="center">Brasseur</h1>

<p align="center"><a href="https://brasseur.0xdba.dev/"><strong>brasseur.0xdba.dev</strong></a> · English · <a href="README.fr.md">Français</a></p>

<p align="center">
  <strong>Homebrew on autopilot</strong><br>
  A free, open-source menu bar app for macOS that keeps your Homebrew apps, formulae and
  casks up to date automatically. Set it and forget it: Homebrew manages your packages,
  Brasseur manages Homebrew.
</p>

<p align="center">
  <a href="https://github.com/dorianbayart/brasseur/releases/latest"><img alt="Download the latest release" src="https://img.shields.io/github/v/release/dorianbayart/brasseur?label=download&color=DB7319"></a>
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-555">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-555">
  <a href="LICENSE"><img alt="AGPL-3.0 license" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <a href="https://github.com/sponsors/dorianbayart"><img alt="Sponsor Brasseur on GitHub" src="https://img.shields.io/badge/sponsor-%E2%99%A5-EA4AAA?logo=githubsponsors&logoColor=white"></a>
</p>

<p align="center">
  <img src="docs/images/en/hero.jpg" alt="Brasseur, Homebrew on autopilot: the Homebrew updates window and the macOS menu bar menu">
</p>

```sh
brew install dorianbayart/tap/brasseur
```

## Why Brasseur

With Homebrew, every update is done by hand, in the terminal. You have to know that
`brew update` doesn't actually update anything, that apps are upgraded with `--cask`, and
that some of them only show up with `--greedy`. After a service is upgraded, you still
have to restart it with `brew services restart`: one more command to remember and type.
And you have to remember to do all of this regularly. So you forget, and your packages
fall behind.

With Brasseur, you set it and forget it. It starts when you log in and works quietly from
the menu bar: it checks for new versions, installs each update as soon as it safely can,
without getting in the way of your open apps or your services, and cleans up from time to
time. It even updates itself. Nothing to type, nothing to remember: everything stays up to
date, all the time.

It also pays attention to what's running on your Mac:

- an open app is quit cleanly, updated, then relaunched;
- a program that's in use is never updated while you're using it;
- an upgraded brew service is restarted.

*Brasseur* is French for *brewer*.

## Features

### Automatic Homebrew updates

- **Background checks**: `brew update` and `brew outdated` run on their own, from every hour
  to once a day.
- **Automatic upgrades**: formulae and casks upgrade themselves in the background, with no
  terminal and no command to type.
- **Every app included**: apps that usually update themselves (Chrome, Slack, VS Code…) are
  upgraded too, while a plain `brew upgrade` leaves them out (`--greedy`).
- **Taps included**: `brew update` refreshes every tap, and packages from third-party taps
  (`brew tap`) are upgraded like the others.
- **Upgraded services restarted**: a `brew services` service is restarted after its
  upgrade.
- **Regular cleanup**: `brew cleanup` every 7 days, in the background.
- **Notifications**: the menu bar icon shows how many updates are pending, with an
  optional badge on the Dock icon and a notification when new versions come out.
- **Self-updating**: installed with Homebrew, Brasseur keeps itself up to date too.

### Safe with what's running

- **Open apps**: automatic upgrades wait until an app is closed. When you click "Upgrade
  All", open apps are quit cleanly, upgraded, then relaunched. Or left alone, if you
  prefer.
- **Programs in use**: a command-line tool or a service is never upgraded while it's
  running. "Upgrade All Except Packages in Use" takes care of everything else in
  one click.
- **Administrator password**: apps installed from a `.pkg` are never upgraded
  automatically. The password is asked for when you click, then forgotten once the
  operation is done.
- **Pinned and ignored packages**: packages pinned with `brew pin`, or ignored with a
  right-click, are left out of bulk upgrades.

### A complete Homebrew GUI

- **Updates**: apps, formulae and dependencies, with badges that show each package's state.
  Upgrade one package, the selection, or everything.
- **Installed packages**: version, size, location and what's using it. Filter by apps,
  formulae or packages in use, and uninstall (with an optional `--zap` for casks).
- **Search and install**: search Homebrew formulae and casks by name and description, then
  install in one click.
- **Deprecated packages**: when a package is deprecated or disabled in Homebrew, Brasseur
  explains why and what Homebrew suggests instead.
- **Maintenance**: `brew cleanup`, `brew autoremove` and `brew doctor` from the Brew menu.
- **Log**: the live output of every brew command. When something fails, a banner takes
  you to the log.
- **One operation at a time**: everything that changes brew goes through a queue. "Stop"
  (⌘.) interrupts the current operation and empties the queue.

### Light in the background

- Background commands run at low priority (`taskpolicy`), and brew downloads one file at
  a time.
- Checks pause while offline, and run again when the network comes back and after sleep.
- Nothing is upgraded while the Mac is asleep.
- A failed upgrade is retried later on its own.

### Simple to set up

- **Everything is adjustable, and simple**: check frequency, automatic upgrades, open
  apps, services, Dock icon… A few clear options, nothing more.
- **Launch at login**: Brasseur starts when you log in and waits in the menu bar.
- **In English and French**: the app is available in both languages and follows your
  macOS language.

### Private and open source

- No account, no analytics, no server of its own. Brasseur only downloads package icons
  from their websites; everything else is done by Homebrew.
- Free software under the AGPL-3.0 license.

## Updates

<img src="docs/images/en/updates.png" alt="Brasseur: list of available Homebrew updates for apps and formulae">

Apps first, then formulae, then dependencies. Upgrade one package, the selection,
everything, or **everything except packages in use**. Each package carries badges that
show its state: `in use`, `service`, `admin`, `pinned`, `ignored`, `deprecated`…

A package is "in use" when one of its executables is running (real path under
`Cellar/`, `Caskroom/` or inside its `.app`) or when its brew service is started.

## In the menu bar

<img src="docs/images/en/menu.png" width="440" align="right" alt="Brasseur's menu in the macOS menu bar, with pending Homebrew updates">

The icon shows how many updates are pending.

- **Click** to open the menu: the list of updates, "Upgrade All", "Check for Updates",
  settings.
- **Double-click** to open the window.

Optional: a badge on the Dock icon and a notification when new versions come out.

Closing the window doesn't quit the app: Brasseur stays in the menu bar.

<br clear="right">

## Installed packages

<img src="docs/images/en/installed.png" alt="Brasseur: list of installed Homebrew packages with version and size">

Every package with its version and size, filtered by type (formulae, casks) or by state
(in use). Dependencies are hidden by default. Select a package to see its details; you
can uninstall it from there (with an optional `--zap` for casks).

## Search and install

<img src="docs/images/en/search.png" alt="Brasseur: searching Homebrew for a package, with its details and install button">

Search by name and description, sorted by relevance, then alphabetically. The details
show the version, website, dependencies and caveats. If a package is deprecated or
disabled in Homebrew, they explain why and what to use instead. One-click install.

## Settings

<img src="docs/images/en/settings.png" width="440" align="right" alt="Brasseur settings: automatic checks and automatic Homebrew upgrades">

- **Automatic checks**: `brew update` at an interval you choose. Paused while offline,
  run again when the network comes back and after sleep, retried 15 min after a failure.
- **Automatic upgrade**: anything that isn't in use, ignored, pinned or protected by the
  administrator password upgrades itself, but never while the Mac is asleep. A failure is
  retried after 6 h, or after 15 min if the download was cut off.
- **Open apps**: quit and relaunch them, or leave them alone.
- **Services**: restart the ones that were upgraded.
- **Application**: Dock icon, window at launch, and launch at login.

<br clear="right">

## Under the hood

- If an app's disk image is busy during its upgrade, Brasseur tries again once, 20 s
  later.
- A network share that stops responding blocks Spotlight searches, and therefore brew.
  After 10 s, Brasseur stops the stuck search and tells you which shares are at fault.
- Keyboard shortcuts: ⌘R checks for updates, ⇧⌘U upgrades everything except packages in
  use, ⌘. stops the current operation.

## Install

You need macOS 15 or later on an Apple silicon Mac, and [Homebrew](https://brew.sh).

```sh
brew install dorianbayart/tap/brasseur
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

To uninstall it, along with its settings:

```sh
brew uninstall --zap brasseur
```

## FAQ

### How do I update all my Homebrew packages automatically?

Install Brasseur, turn on "Launch at login", and forget about it: it runs `brew update` on
its own, then upgrades every formula and cask that isn't in use. There's no cron job, launchd agent or script to
write, and no command to remember.

### What's the difference between `brew update` and `brew upgrade`?

`brew update` only downloads the latest list of packages; it doesn't upgrade anything.
`brew upgrade` installs the new versions. Brasseur does both for you, and also handles
apps (casks), apps that update themselves (`--greedy`) and brew services.

### Does Brasseur update apps like Chrome, Slack or VS Code?

Yes, if they were installed with Homebrew. These apps update themselves, so a plain
`brew upgrade` leaves them out. Brasseur upgrades them like any other package, as soon as
they're closed.

### Will Brasseur upgrade an app or tool I'm using?

Not automatically. A program is never upgraded while it's running: it's upgraded as soon
as it's no longer in use. When you click "Upgrade All" yourself, open
apps are quit, upgraded and relaunched for you (you can turn this off in the settings).

### Is Brasseur a Homebrew GUI?

Yes, and more. You can browse, search, install, upgrade and uninstall packages in a
native macOS window. But the main point is that you don't have to open it: Brasseur takes
care of updates on its own, from the menu bar.

### Does it work on Intel Macs?

Not for now: Brasseur needs an Apple silicon Mac with macOS 15 or later.

### Does Brasseur collect any data?

No. There's no account, no analytics and no server. Brasseur only downloads package icons
from their websites; everything else is done by Homebrew.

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
