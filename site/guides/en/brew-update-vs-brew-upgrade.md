+++
order = 2
slug = "brew-update-vs-brew-upgrade"
short = "brew update vs brew upgrade"
title = "brew update vs brew upgrade: what's the difference?"
h1 = "brew update vs brew upgrade: what's the difference?"
description = "brew update refreshes Homebrew and its list of packages; brew upgrade installs the new versions. What each command does, with brew outdated and brew pin."
summary = "`brew update` refreshes the list of packages; `brew upgrade` installs the new versions. What each one does, and the commands that go with them."
published = 2026-12-11
updated = 2026-12-11
+++
## In short

- `brew update` fetches the newest version of Homebrew and the latest list of formulae and casks. It doesn't upgrade any package.
- `brew upgrade` installs the new versions of your outdated packages.

To bring everything up to date, run both, in this order:

```sh
brew update
brew upgrade
```

## brew update

It updates Homebrew itself and what it knows about each package: versions, dependencies, new formulae and casks. Your installed packages don't change.

You rarely need to run it by hand: `brew install`, `brew upgrade` and `brew tap` run it first when the last update is more than 24 hours old.

## brew outdated

It lists the packages that have a newer version, without changing anything:

```sh
brew outdated
```

Add `--greedy` to also list apps that update themselves.

## brew upgrade

It upgrades every outdated package that isn't pinned, then removes the old versions. You can also pick one type of package, or one package:

```sh
brew upgrade --formula
brew upgrade --cask
brew upgrade wget
```

Useful options:

- `--dry-run` (`-n`) shows what would be upgraded, without upgrading anything.
- `--yes` (`-y`) skips the confirmation that Homebrew asks for since version 6.
- `--greedy` includes apps that update themselves. See [`brew upgrade --greedy`](/guides/brew-upgrade-greedy/).

## Keep a package on its version

`brew pin` leaves a package out of `brew upgrade`, until you run `brew unpin`:

```sh
brew pin postgresql@16
brew unpin postgresql@16
```

## Run both automatically

Brasseur runs `brew update` and `brew outdated` in the background, then upgrades each package once it's no longer in use. See [how to update Homebrew automatically](/guides/update-homebrew-automatically/).
