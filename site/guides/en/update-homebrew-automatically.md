+++
order = 1
slug = "update-homebrew-automatically"
short = "Update Homebrew automatically"
title = "How to update Homebrew automatically on a Mac"
h1 = "How to update Homebrew automatically on a Mac"
description = "Homebrew never upgrades your packages on its own. How to keep every app, formula and cask up to date automatically, without breaking what's running."
summary = "Homebrew never upgrades anything on its own. How to keep every package up to date without thinking about it, and without breaking what's running."
published = 2026-12-11
updated = 2026-12-19
+++
## What Homebrew does on its own

Homebrew runs `brew update` before some commands, like `brew install` or `brew upgrade`, when the last update is more than 24 hours old. But it never upgrades a package by itself: until you run `brew upgrade`, your apps and formulae stay on their old version.

To catch up by hand:

```sh
brew update
brew upgrade
```

## The simple way: Brasseur

Brasseur is a free menu bar app that does it for you. It checks for new versions in the background, every 4 hours, every day or every 7 days, as you prefer, and upgrades each package as soon as it safely can.

```sh
brew install dorianbayart/tap/brasseur
```

Open it once and turn on **Launch at login** in its settings. That's it. From then on:

- It upgrades formulae and casks, including apps that update themselves (`--greedy`).
- It waits until an app or a command-line tool is no longer in use.
- It restarts a `brew services` service after its upgrade.
- It runs `brew cleanup` every 7 days, and updates itself.

It needs macOS 15 or later on an Apple silicon Mac.

To upgrade everything right away, click **Upgrade All** in its menu. The mug fills up, and you see each package come up to date.

![Video: in Brasseur's menu, a click on Upgrade All. The mug fills up, and each package goes from “queued” to “up to date”.](clip-maj)

## Upgrade right away, or wait a little?

Attackers sometimes slip malware into an app's update. That compromised version is often spotted and pulled within a few days, but an automatic upgrade can install it before that. Waiting protects you, but it also delays urgent security fixes. The choice is yours, with the **Wait before upgrading an app** setting:

- **No** (the default): security fixes arrive as early as possible, but so does a compromised version.
- **24 hours** or **3 days**: every new version waits that long after its release. To skip the wait, click **Upgrade Now** next to the app.

![Brasseur's settings, Updates tab: how often it checks, and Wait before upgrading an app set to No, 24 hours or 3 days](guide-settings)

If an app releases versions so often that none gets through the delay, Brasseur installs the latest one after 7 days. Formulae never wait: that's where urgent fixes matter most, and Homebrew reviews and builds the ones in its official repository.

The delay is no guarantee: a compromised version can go unnoticed for longer, and an app that updates itself (Chrome, Slack…) may do so without waiting for Brasseur.

## Why a scheduled brew upgrade isn't enough

A cron job, a launchd script or a tool like homebrew-autoupdate runs `brew upgrade` on a schedule, without checking what's running. That's where things break:

- **Open apps:** Homebrew quits a running app to upgrade it, then reopens it, even in the middle of your work.
- **Services:** an upgraded service keeps running the old version until it's restarted. See [how to restart brew services](/guides/restart-brew-services-after-upgrade/).
- **Apps that update themselves** (Chrome, Slack, VS Code…): a plain `brew upgrade` may skip some of them. See [`brew upgrade --greedy`](/guides/brew-upgrade-greedy/).
- **The administrator password:** some casks ask for it, right in the middle of a background run.

Brasseur handles each of these: it waits for apps and tools to be closed, restarts services, includes every app, and only asks for the password when you click.
