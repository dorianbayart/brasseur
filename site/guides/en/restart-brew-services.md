+++
order = 4
slug = "restart-brew-services-after-upgrade"
short = "Restart brew services"
title = "How to restart brew services after an upgrade"
h1 = "How to restart brew services after an upgrade"
description = "After brew upgrade, a running service like PostgreSQL, Redis or nginx keeps the old version until it's restarted. The commands to check and restart it."
summary = "An upgraded service keeps running the old version until it's restarted. How to check and restart it with `brew services`."
published = 2026-12-11
updated = 2026-12-11
+++
## Why restart

`brew upgrade` installs the new version of a formula, but doesn't touch the process that's already running. A service started with `brew services`, like PostgreSQL, Redis or nginx, keeps running the old version until it's restarted.

## List your services

```sh
brew services list
```

The **Status** column shows which ones are started.

## Restart one service, or all of them

```sh
brew services restart postgresql@16
```

```sh
brew services restart --all
```

`restart` stops the service if needed, starts it again, and registers it to start at login. A service started with `sudo` is restarted with `sudo` too.

## After every upgrade

Restart each upgraded service right after `brew upgrade`. To see beforehand which ones will be upgraded:

```sh
brew outdated --formula
```

## With Brasseur

Brasseur restarts a running service right after upgrading it. Automatic upgrades leave a running service alone: it's upgraded when you click **Upgrade All**, or once it's stopped.
