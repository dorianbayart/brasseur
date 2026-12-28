<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Brasseur app icon">
</p>

<h1 align="center">Brasseur</h1>

<p align="center">
  <strong>Homebrew on autopilot.</strong> A free, open-source macOS menu bar app that updates
  your Homebrew formulae and casks automatically, without breaking what's running.
</p>

<p align="center">
  <a href="https://github.com/dorianbayart/brasseur/releases/latest"><img alt="Download the latest release" src="https://img.shields.io/github/v/release/dorianbayart/brasseur?label=download&color=DB7319"></a>
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-555">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple%20silicon-arm64-555">
  <a href="LICENSE"><img alt="AGPL-3.0 license" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
</p>

<p align="center">
  <a href="https://brasseur.0xdba.dev/"><strong>Website</strong></a> ·
  <a href="https://brasseur.0xdba.dev/guides/">Homebrew guides</a> ·
  <a href="https://brasseur.0xdba.dev/compare/">Compare</a> ·
  <a href="README.fr.md">Français</a>
</p>

<p align="center">
  <img src="docs/images/en/hero.jpg" alt="Brasseur, Homebrew on autopilot: the window listing Homebrew updates and the Brasseur menu in the macOS menu bar">
</p>

```sh
brew install dorianbayart/tap/brasseur
```

Then open Brasseur and turn on **Launch at login** in its settings. By default, it checks
for updates every 4 hours and upgrades every package that isn't in use. Both can be changed
or turned off there.

## What it does

- **Updates Homebrew on its own:** `brew update`, then upgrades formulae and casks in the
  background, including apps that update themselves (`--greedy`) and third-party taps.
- **Never breaks what's running:** a tool, app or service in use is upgraded once it's no
  longer in use. **Upgrade All** quits open apps cleanly, upgrades them, then relaunches
  them.
- **Manages brew services:** it restarts them after an upgrade, and shows which ones are
  running, with their ports. Start or stop one, or choose whether it starts at login, from
  the window or right from the menu bar.
- **Takes care of apps installed without Homebrew:** Brasseur finds the ones Homebrew
  knows. Click **Adopt**, and they're updated with the rest. Your data and settings stay
  in place.
- **No surprise password prompts:** some apps need the administrator password to update,
  such as those installed from a `.pkg`. Brasseur asks for it, or for your fingerprint,
  only when you click, then keeps it for 15 minutes: a series of upgrades asks only once.
- **Can wait before upgrading an app:** 24 hours or 3 days after a version comes out, to
  lower the risk of installing a compromised one. Off by default.
- **Optimized, prepared-ahead downloads:** Brasseur can download updates before installing
  them, 15 minutes before the delay ends if there is one. In a series of upgrades, the next
  app downloads while the previous one installs. On by default.
- **Installs the same apps on another Mac:** export the list of your apps, import it on the
  other Mac, and choose what Brasseur installs there.
- **A full Homebrew GUI:** updates, installed packages, search, install, uninstall,
  `brew cleanup`, `brew autoremove`, `brew doctor`, and the live output of every command.
- **Light and private:** low priority, one download at a time, no account, no analytics,
  no server. In English and French.

*Brasseur* is French for *brewer*.

<p align="center">
  <img src="docs/images/en/updates.png" alt="Brasseur window listing the available Homebrew updates for apps and formulae, with “in use” badges">
</p>

<p align="center">
  <img src="docs/images/en/menu.png" width="440" alt="Brasseur menu in the macOS menu bar during a Homebrew upgrade: a beer mug filling up, and the status of each package">
</p>

## How it works

Brasseur only drives the `brew` command you already have (`/opt/homebrew` or `/usr/local`).
It has no package database of its own.

**Checking.** At the interval you choose (every 4 hours, every day or every 7 days; 4 hours
by default), Brasseur runs `brew update`, then reads the state of your packages with
`brew info --json=v2 --installed`, `brew outdated --json=v2 --greedy` and
`brew services list --json`. Checks pause while offline, run again when the network comes
back or the Mac wakes up, and a failed check is retried after 15 minutes.

**Knowing what's in use.** Every 10 seconds, and whenever an app opens or quits, Brasseur
lists the running processes and resolves the real path of each executable. A process
under `Cellar/<formula>`, under `Caskroom/<cask>`, or inside an `.app` installed by a cask
marks that package as in use. So does a brew service that is started. App extensions
launched by macOS (widgets…) are shown, but don't block an upgrade.

**Upgrading automatically.** Only packages that aren't in use, pinned (`brew pin`) or
ignored:

- formulae with `brew upgrade --formula --yes`, and `HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1`
  so that a package in use isn't upgraded as a dependent of another one. Formulae linked to a
  package that keeps its version wait with it (see below);
- casks one at a time with `brew upgrade --cask --yes --greedy`. A cask that needs the
  administrator password is upgraded only if you entered it less than 15 minutes ago.
  Otherwise it waits, and no window opens;
- never while the Mac is asleep. A failed upgrade is retried after 6 hours, or after 15
  minutes if the download was cut off.

**Waiting before upgrading an app.** A compromised version of an app is often spotted and
pulled within a few days. In the settings, you can make Brasseur wait 24 hours or 3 days
after a version comes out. The downside: urgent security fixes arrive later too. To skip
the wait for an app, click **Upgrade Now**.

- The delay counts from the release, not from the moment Brasseur finds it. The date comes
  from the cask's public history on GitHub, or from the tap's own history on your Mac.
- Every new version waits in turn. If an app releases versions so often that none gets
  through the delay, Brasseur installs the latest one after 7 days.
- Formulae never wait: that's where urgent fixes matter most, and Homebrew reviews and
  builds the ones in its official repository.
- The delay is no guarantee: a compromised version can go unnoticed for longer, and
  an app that updates itself (Chrome, Slack…) may do so without waiting for Brasseur.

**Preparing downloads.** With **Download ahead of installation when possible** turned on,
Brasseur downloads updates with `brew fetch`, without installing them:

- with no delay, as soon as an update is found; with a delay, in the last 15 minutes of
  the wait, so that a compromised version has had time to be spotted;
- during an automatic upgrade, the next app downloads while the previous one installs;
- an app that is open, or that needs the administrator password, already has its file:
  when you quit it or enter the password, installation starts without waiting for the
  download;
- one download at a time, at low priority, and never alongside a brew command other than
  an upgrade. An interrupted download resumes where it stopped.

**Upgrading linked formulae together.** If node is in use, upgrading only simdjson, one of
its libraries, could keep it from launching next time. So when an outdated formula keeps its
version (in use, ignored or pinned), Brasseur holds back:

- its outdated dependencies, unless Homebrew's compatibility number says that the new version
  can replace the old one. Without a number, they wait;
- the outdated formulae that depend on one that is waiting, then their own dependencies, and
  so on.

The table and the log say which formula they are waiting for. Their files are downloaded
ahead of time, and everything is upgraded together as soon as possible. If you upgrade one of
them yourself, Brasseur first tells you what it could break.

**Keeping running programs safe.** Formulae in use, and their dependencies, keep their
old version on disk: they are passed to `HOMEBREW_NO_CLEANUP_FORMULAE`, so neither the
upgrade nor the weekly `brew cleanup` deletes files they are running from.

**Upgrade All.** Open apps are asked to quit, as with ⌘Q. If one doesn't quit (a
confirmation dialog, for example), its upgrade is skipped. Once upgraded, apps are
relaunched in the background, and services you started are restarted with
`brew services restart`. A service started with `sudo` is left for you to restart: the
log gives the exact command.

**The administrator password.** Brasseur knows in advance which casks need it: those that
install a `.pkg` or change the system when they uninstall. A cask that asks for it anyway
is remembered for next time. Brasseur asks for the password when you click, checks it right
away with `sudo`, then passes it to brew through `SUDO_ASKPASS`.

- It keeps it in memory for 15 minutes after you enter it. During that time nothing asks
  again, and automatic upgrades use it.
- With Touch ID, type it once and leave **Use Touch ID next time** ticked. After that, the
  same window takes your fingerprint, or the password if you'd rather type it.
- For Touch ID, the password is saved in `~/Library/Application Support/Brasseur`,
  encrypted with a key from the Mac's Secure Enclave. That key only works after your
  fingerprint or your Mac password. If your fingerprints or your password change, Brasseur
  asks for it again. To delete it, untick **Use Touch ID** in the password window.

**Adopting an app.** Brasseur compares the apps in `/Applications` and `~/Applications`
with the public list of casks (`formulae.brew.sh`, downloaded at most once a day). An app
is listed when both its name and its identifier match a cask. App Store apps and apps that
use a `.pkg` are left out. An app that's up to date or newer is adopted with
`brew install --cask --adopt`. An outdated one is replaced with `--force`: depending on
the app, `--adopt` would fail or leave it at its old version. A copy of the app is kept
during the operation, and put back if Homebrew removed the app without installing the new
one.

**Exporting and importing the app list.** Both commands are in the **File** menu. The list
is a Brewfile, made with `brew bundle dump`, and `brew bundle` can read it too. A Brewfile
is a program: Brasseur doesn't run it, it only reads the names of the apps and formulae,
then shows the ones that are missing. Nothing is installed until you agree. Packages from
third-party taps, which Homebrew doesn't review, aren't selected for you. The ones you
choose are installed one by one with `brew install`, and a failure doesn't stop the rest.
App Store apps and VS Code extensions are ignored.

**Managing services.** Brasseur reads your services with `brew services info --all --json`,
and their ports with `netstat`, including the ports of the processes a service starts.
**Start** runs a service for this session only (`brew services run`), unless it's set to
start at login. **Stop** keeps that setting (`brew services stop --keep`). The **Launch at
login** checkbox adds or removes the service's file in `~/Library/LaunchAgents` with
`brew services start` or `brew services stop`. Homebrew only does that for a stopped service,
so changing the setting restarts a running one. A service started with `sudo` starts with
the Mac, and `brew services` doesn't see it without `sudo`: Brasseur reads it with
`launchctl`, and asks for the administrator password when you click. In the menu bar, the
**Services** menu stays open after an action, so you can stop a service, then take it off
login.

**Staying in the background.** Background commands run at low priority through
`taskpolicy`, with `HOMEBREW_DOWNLOAD_CONCURRENCY=1`. Everything that changes brew goes
through a single queue. **Stop** (⌘.) interrupts the current operation and empties the
queue.

**Updating itself.** Installed with Homebrew, Brasseur upgrades itself last: once nothing
else is left to upgrade and none of its windows are open, it quits, runs `brew upgrade`,
and relaunches.

**Seeing what happened.** The **Log** section of the window shows the output of every
brew command, live. When something fails, a banner leads to it.

**From the Terminal, or with Claude.** The `brasseur` command does what the app does:
`brasseur status` tells what is waiting, `brasseur upgrade --all` updates what isn't in use,
and `install`, `uninstall`, `services`, `handover` and the others do the rest
(`brasseur help` lists them all). It doesn't run brew itself: it hands the work to Brasseur,
and opens it if needed. So the same rules apply: release delay, ignored apps, apps in use
left out, one operation at a time, and everything shows in the log. When the administrator
password is needed, Brasseur asks for it in its window, as from the app. `brasseur mcp`
starts an MCP server, so Claude or another assistant can manage your apps the same way.

```sh
claude mcp add brasseur -- brasseur mcp
```

Installed with Homebrew, Brasseur adds the `brasseur` command. Installed by hand, the command
is inside the app: `Brasseur.app/Contents/MacOS/Brasseur`.

## Install

You need macOS 15 or later on an Apple silicon Mac, and [Homebrew](https://brew.sh).
Intel Macs aren't supported for now.

```sh
brew install dorianbayart/tap/brasseur
```

You can also install it by hand: download `Brasseur-<version>.zip` from the
[latest release](https://github.com/dorianbayart/brasseur/releases/latest), unzip it and
put `Brasseur.app` in `~/Applications` or `/Applications`. Installed this way, it doesn't
update itself.

Brasseur is signed with its own certificate but not notarized by Apple (that requires a paid
Apple developer account). With Homebrew, the download is checked against the SHA-256 in the
cask and the app opens right away. If you downloaded it by hand, macOS blocks it the first
time you open it: click **Done** in the warning, open **System Settings ›
Privacy & Security**, click **Open Anyway** next to Brasseur, then confirm. Or remove the
quarantine in the terminal (adjust the path if you put the app in `/Applications`):

```sh
xattr -dr com.apple.quarantine ~/Applications/Brasseur.app
```

If you'd rather not trust a binary, [build it from source](CONTRIBUTING.md#build)
with the Command Line Tools.

To uninstall Brasseur and its settings:

```sh
brew uninstall --zap brasseur
```

## Brasseur and the alternatives

TopOff, AutoBrew, homebrew-autoupdate and BrewUI also help keep Homebrew up to date.
Brasseur is the only one of them that leaves apps, tools and services in use alone and
restarts upgraded services. The others have their own strengths: notarization, an update
history, Intel support, or no app to keep running.
[The full comparison](https://brasseur.0xdba.dev/compare/) shows what each one does better.

## Homebrew guides

Short guides on the website, with the exact commands:

- [How to update Homebrew automatically on a Mac](https://brasseur.0xdba.dev/guides/update-homebrew-automatically/)
- [`brew update` vs `brew upgrade`: what's the difference?](https://brasseur.0xdba.dev/guides/brew-update-vs-brew-upgrade/)
- [`brew upgrade --greedy`: update Chrome, Slack and VS Code](https://brasseur.0xdba.dev/guides/brew-upgrade-greedy/)
- [How to restart brew services after an upgrade](https://brasseur.0xdba.dev/guides/restart-brew-services-after-upgrade/)
- [How to manage brew services: ports, start, stop and launch at login](https://brasseur.0xdba.dev/guides/manage-brew-services/)
- [`brew install --adopt`: manage an installed app with Homebrew](https://brasseur.0xdba.dev/guides/brew-install-adopt/)
- [Brewfile: reinstall your Homebrew apps on a new Mac](https://brasseur.0xdba.dev/guides/homebrew-new-mac-brewfile/)

## Reporting a bug

[Open an issue](https://github.com/dorianbayart/brasseur/issues) with:

- your Brasseur and macOS versions;
- the lines of the **Log** around the failure;
- the output of `/Applications/Brasseur.app/Contents/MacOS/Brasseur --selftest`, which
  reads brew's state without opening a window (start the path with `~/Applications` if
  that's where the app is).

## Contributing

Brasseur is written in Swift and SwiftUI, and builds with the Command Line Tools alone (no
Xcode):

```sh
./scripts/build.sh install   # builds build/Brasseur.app, copies it to ~/Applications and relaunches it
```

[CONTRIBUTING.md](CONTRIBUTING.md) explains the code layout, translations and how a
version is released.

## Support Brasseur

If Brasseur saves you a few commands, **star the repository**: it helps other Mac users
find it. To support its development:
[GitHub Sponsors](https://github.com/sponsors/dorianbayart) ·
[Ko-fi](https://ko-fi.com/0xdba) · [Liberapay](https://liberapay.com/0xdba).

## License

Copyright © 2026 Dorian Bayart.

Brasseur is free software, released under the
[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).

You can use, study, modify and redistribute it. In return, any modified version you
distribute, or let others use over a network, must be published under the same license,
with its complete source code. So nobody can turn Brasseur into a closed product.

Brasseur is not affiliated with the Homebrew project.
