# What's new

[Français](CHANGELOG.fr.md)

## 1.7.7 — 2026-12-28

- Fixed: a tool in use, such as node, could stop launching after one of its libraries was upgraded.
- Brasseur warns you before an upgrade that may break another tool.

## 1.7.5 — 2026-12-28

- Updates are now downloaded ahead of time by default.
- When a new version of macOS keeps Brasseur from checking something, it says so instead of showing wrong information.

## 1.7.4 — 2026-12-28

- Fixed: on macOS 27, the menu icons had disappeared.

## 1.7.3 — 2026-12-28

- Fixed: after moving to a new version of macOS, Brasseur wrongly reported that the check for updates had failed.

## 1.7.2 — 2026-12-28

- Fixed: on macOS 27, running services had lost their purple dot in the menu.
- Fixed: on macOS 27, the ports used by services no longer appeared.
- Fixed: on macOS 27, Full Disk Access was shown as not granted, even when it was.

## 1.7.1 — 2026-12-24

- Download progress is now shown live.
- Fixed: the menu sometimes showed duplicate rows and extra separator lines.

## 1.7.0 — 2026-12-23

- Optimized, prepared-ahead downloads: Brasseur can download updates before installing them.

## 1.6.1 — 2026-12-21

- A new What's New section shows what changes in each version.

## 1.6.0 — 2026-12-21

- Control Brasseur from the Terminal too, with the `brasseur` command.
- AI assistants can now control Brasseur, through its MCP server.
- Brasseur shows in the Dock and in ⌘-Tab while its window is open.

## 1.5.2 — 2026-12-20

- The Search section shows what's trending on Homebrew over the last 30 days.

## 1.5.1 — 2026-12-19

- Fixed: the checkmark in the services menu was misaligned.

## 1.5.0 — 2026-12-19

- Brasseur can now manage your brew services.
- Touch ID can replace typing the administrator password.
- Brasseur remembers the administrator password for 15 minutes, so it doesn't ask again.

## 1.4.1 — 2026-12-19

- Before you uninstall a package, its details show which packages need it.
- A badge on the menu bar icon and the Dock icon shows how many updates are waiting.
- Drop a Brewfile on the window to install its apps.
- Apps can show their real icon, fetched from their website.
- Fixed: an installed app from a third-party tap was offered for install.

## 1.4.0 — 2026-12-18

- No more granting Brasseur its macOS permissions again after every update.
- Settings show the macOS permissions Brasseur needs, one click away.
- Fixed: uninstalling an app stayed stuck after an interrupted attempt.

## 1.3.2 — 2026-12-17

- The About window links to the website, the code on GitHub and donations.

## 1.3.1 — 2026-12-17

- Settings open in the main window.
- Choose how often Brasseur checks for updates.

## 1.3.0 — 2026-12-17

- For extra safety, apps can wait a few days after their release before being updated.
- Export your app list to reinstall your apps on another Mac.

## 1.2.0 — 2026-12-17

- Brasseur finds the apps you installed by hand and hands them over to Homebrew, which keeps them up to date.

## 1.1.0 — 2026-12-16

- A new menu bar menu shows updates as they happen.

## 1.0.4 — 2026-12-12

- The About window shows Brasseur's version.

## 1.0.3 — 2026-12-12

- Brasseur has a new icon.

## 1.0.2 — 2026-12-12

- Brasseur asks before quitting an app to update it.
- A panel shows the details of each package.
- The log shows up faster.

## 1.0.1 — 2026-12-10

- Installed with Homebrew, Brasseur updates itself.
- Automatic updates wait for the Mac to wake up.
- Fixed: an app with a running widget wasn't updated.

## 1.0.0 — 2026-11-03

- First release of Brasseur.
