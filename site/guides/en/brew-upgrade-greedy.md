+++
order = 3
slug = "brew-upgrade-greedy"
short = "brew upgrade --greedy"
title = "brew upgrade --greedy: update Chrome, Slack and VS Code"
h1 = "brew upgrade --greedy: update apps that update themselves"
description = "Why brew upgrade skips Chrome, Slack, VS Code and other apps that update themselves, and how to include them with --greedy or HOMEBREW_UPGRADE_GREEDY."
summary = "Why `brew upgrade` skips some apps like Chrome or Slack, and how to include them with `--greedy`."
published = 2026-12-11
updated = 2026-12-11
+++
## Why brew upgrade skips some apps

Two kinds of casks get special treatment:

- **`auto_updates true`:** the app updates itself, like Chrome, Slack or VS Code.
- **`version :latest`:** Homebrew doesn't track a version number for the app.

Since Homebrew 5.1, `brew upgrade` upgrades an `auto_updates` app when it sees that the app on disk is older than the version it knows. But some of these casks, and every `version :latest` cask, still need `--greedy`. Homebrew reminds you of it after `brew upgrade`.

## See what --greedy adds

```sh
brew outdated --greedy
```

## Upgrade them

```sh
brew upgrade --greedy
```

Finer options:

- `--greedy-auto-updates` adds only the `auto_updates` apps.
- `--greedy-latest` adds only the `version :latest` casks.

To include them every time, add this line to your shell configuration (`~/.zshrc`):

```sh
export HOMEBREW_UPGRADE_GREEDY=1
```

Or, for a list of casks only:

```sh
export HOMEBREW_UPGRADE_GREEDY_CASKS="google-chrome slack visual-studio-code"
```

## Apps that are open

Homebrew quits a running app to upgrade it, then reopens it. Add `--no-quit` to keep it open.

## With Brasseur

Brasseur always upgrades with `--greedy`, so apps that update themselves stay up to date like the rest. Automatic upgrades wait until the app is closed: nothing quits in the middle of your work.
