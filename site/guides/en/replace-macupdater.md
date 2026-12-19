+++
order = 6
slug = "macupdater-alternative"
short = "MacUpdater alternative"
title = "MacUpdater alternative: keep your Mac apps up to date"
h1 = "MacUpdater is discontinued: how to replace it"
description = "MacUpdater was discontinued on January 1, 2026. How to replace it with Brasseur, a free and open-source app, and what to do about other apps."
summary = "Brasseur is a free and open-source app that updates your Mac apps on its own. How to set it up, and what to do about the apps it doesn't update."
published = 2026-12-17
updated = 2026-12-19
+++
## In short

[Brasseur](/) can replace MacUpdater for many apps. From the menu bar, it automatically updates the ones that are available in Homebrew, a free catalog of several thousand apps. It doesn't handle everything: see [the apps it doesn't update](#apps-brasseur-doesn-t-update).

You need an Apple silicon Mac with macOS 15 or later. For an Intel Mac or macOS 14, [our comparison](/compare/) covers other tools.

MacUpdater was discontinued on January 1, 2026. The last version, 3.5, is free and still opens, but [according to its developer](https://www.corecode.io/macupdater/faq.html):

- It's no longer supported, and may offer a beta version by mistake.
- It can update about 3,500 apps, down from 7,000, and that number will keep falling.
- For other apps, it only tells you about new versions, and its server is due to be turned off after 2026.

## Switch to Brasseur

### 1. Install Homebrew

Homebrew downloads and installs apps: the same ones you'd get from their developer's website. Brasseur uses it to update them for you. If you already have Homebrew, go to step 2.

Press ⌘ Space, type **Terminal**, and press Return. Paste this command into the window, then press Return:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

It's the official command from [brew.sh](https://brew.sh). It asks for your password, and you need an administrator account. Nothing shows up while you type, and that's normal. Then press Return to confirm.

The installation can take several minutes. At the end, you can ignore the commands listed under “Next steps”.

### 2. Install Brasseur

Open a new Terminal window with ⌘N, then run:

```sh
brew install dorianbayart/tap/brasseur
```

Homebrew asks you to confirm, because Brasseur isn't in its official catalog. Press **y** (yes) at each question. After that, you won't need the Terminal anymore.

### 3. Let Homebrew adopt your apps

Open Brasseur from the Applications folder. The **To Adopt** section lists the apps you installed yourself that Homebrew knows about. Click **Adopt** next to an app, or **Adopt All**.

![The To Adopt section of Brasseur: two apps installed by hand, each with an Adopt button](guide-adopt)

The app stays in your Applications folder, with your data and settings. If it's outdated, it's updated right away.

For the details, see [how to manage an already installed app](/guides/brew-install-adopt/).

### 4. Let Brasseur do the rest

In Brasseur's settings, turn on **Launch at login**. Brasseur checks for new versions in the background, and waits until an app is closed to update it.

## You stay in control

- **You choose the apps:** an app you don't adopt stays as it is. To take it off the list, right-click it, then choose **Don't Suggest Again**.
- **You can choose when:** in the settings, turn off **Automatically upgrade packages not in use**. You then start the updates yourself.
- **The administrator password** is only asked for when you click, and it's never saved. So a few apps, like VS Code or Spotify, wait for your click at each update.
- **No permission to grant up front:** if macOS stops Brasseur from changing an app you're adopting, Brasseur tells you which one and offers to open the **App Management** setting.
- **You can stop anytime:** if you uninstall Brasseur, your apps stay where they are. You then update them yourself, as before.

## Apps Brasseur doesn't update

- **App Store apps:** the App Store takes care of them.
- **Other apps missing from To Adopt, like Zoom:** Homebrew doesn't know about them, or they come with their own installer (a `.pkg` file). Look for **Check for Updates** in the app's menu, or download the new version from its website.

## Remove MacUpdater

There's no rush: both apps can stay installed. To remove MacUpdater, turn it off in **System Settings › General › Login Items & Extensions** if it's listed there. Quit it, then move it to the Trash.
