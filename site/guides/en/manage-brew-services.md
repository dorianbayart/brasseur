+++
order = 8
slug = "manage-brew-services"
short = "Manage brew services"
title = "brew services: see what's running, its ports, and what starts at login"
h1 = "How to manage brew services on a Mac"
description = "List your Homebrew services, find the port each one listens on, start one without launching it at login, or stop it from starting: with a menu bar app or the brew services commands."
summary = "List your Homebrew services, find their ports, and choose which ones start at login."
published = 2026-12-19
updated = 2026-12-19
+++
## What a brew service is

Some formulae come with a program meant to run in the background: a database like PostgreSQL or Redis, a web server like nginx, a sync tool like Syncthing. Homebrew calls them services, and has macOS start them for you, now or each time you log in.

## The easy way: Brasseur

[Brasseur](/) is a free menu bar app that keeps everything you installed with Homebrew up to date. Its **Services** section lists every brew service: whether it's running, the ports it listens on, and whether it starts at login. It needs macOS 15 or later on an Apple silicon Mac.

```sh
brew install dorianbayart/tap/brasseur
```

![The Services section of Brasseur: each brew service with its status, its ports, whether it launches at login, and a Start or Stop button](guide-services)

- **Start** and **Stop** don't change whether the service starts at login.
- The **Launch at login** checkbox changes only that, and restarts the service if it's running.
- The same actions are in the menu bar, under **Services**. The menu stays open after each one: stop a service, then take it off login, without opening it again.
- A service started with `sudo` is listed too. Brasseur asks for the administrator password when you click.

![Brasseur's menu in the menu bar, with the Services submenu open: each service with its status and ports, and for syncthing the Stop, Restart and Launch at login actions](guide-services-menu)

After an upgrade, Brasseur also [restarts the services that are running](/guides/restart-brew-services-after-upgrade/), so they run the new version.

## In the terminal

### See which services are running

```sh
brew services list
```

The **Status** column says `started` for a service that's running, and `none` for one that isn't. A service started with `sudo` shows `none` here: run `sudo brew services list` to see it.

### Find the port a service listens on

`brew services` doesn't show ports. Ask macOS which programs are waiting for connections:

```sh
lsof -nP -iTCP -sTCP:LISTEN
```

Look for the service's name in the first column. In the last column, `127.0.0.1` or `[::1]` before the port means only this Mac can connect; `*` means other devices on the network can too. Add `sudo` to see services started with `sudo`.

### Start a service

```sh
brew services start syncthing
```

`start` starts the service now and each time you log in. To start it now only:

```sh
brew services run syncthing
```

### Stop a service

```sh
brew services stop syncthing
```

`stop` stops the service and takes it off login. To stop it but keep it starting at your next login:

```sh
brew services stop --keep syncthing
```

### Change whether it starts at login

Homebrew only changes this for a stopped service: `brew services start` does nothing on a service that's already running. Stop it first.

To make a running service start at login:

```sh
brew services stop syncthing
brew services start syncthing
```

To keep it running, but no longer start it at login:

```sh
brew services stop syncthing
brew services run syncthing
```
