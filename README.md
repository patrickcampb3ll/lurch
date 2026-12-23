<img src="docs/images/icon.png" width="128" alt="Lurch, an unimpressed butler, in front of the moon">

# Lurch

A Mac menu bar app that watches every program that runs. He notices the ones that behave like malware, and the ones that wear your computer out, and offers to deal with them. He has no opinion about it either way.

<img src="docs/images/panel-alert.png" width="330" alt="The panel: Google Chrome has grown very big, with Ignore and Restart Chrome buttons">

## Suspicious programs

Every second Lurch looks at what has started, who signed it, and what started it. He tells you about:

- **An unknown program** running from a temporary or download folder.
- **An impostor** with the name of a part of macOS that Apple didn't make.
- **A program that was changed** after it was signed.
- **Chrome, or a mail or document app, starting a shell or script**, which is what a web page or document breaking out looks like.
- **A fake password window**, or something copying your keychain.
- **Code run straight from a download**, the way "paste this into Terminal" scams work.
- **Anything new that starts by itself** when you log in.

**Allow** means he won't mention that same thing again. **Stop It** ends the program and whatever it started. He never stops a suspicious program by himself.

**What this is not:** a replacement for the protection built into macOS, so leave that on. Lurch sees a program just after it starts and can't block it beforehand. Something that is over in less than a second can slip past, and so can malware that behaves like an ordinary signed app. He doesn't look inside web pages or scan files.

## Who may be listening

Lurch checks how the Mac is connected every 15 seconds, and tells you when:

- **a secure connection was opened and signed again** by an authority that didn't come with macOS. He looks when you join a network.
- **an extra certificate is trusted**, or your web traffic goes through a **proxy**.
- **another device answers as your router** while you stay connected.
- your **DNS** servers or the **hosts file** change, which can lead you to fake sites.

Work networks, VPNs and ad blockers do some of these on purpose; choose **Allow** for those. An attack with a certificate your Mac doesn't trust is stopped by the browser itself, so he doesn't report it.

## Chrome extensions

He tells you when a new extension can read every page, when one gains powers after an update, and when one didn't come from the Chrome Web Store. He judges what an extension is allowed to do, not what it does.

## Missing updates

Once a day he compares your Chrome and macOS with the newest versions, and with the public list of flaws that attackers are using. Nobody can warn about a flaw that is still unknown, but being up to date the day a fix comes out closes most of the gap. He also tells you when Gatekeeper, System Integrity Protection or automatic security updates are off.

## What wears the Mac out

- **Busy:** a process that averages half a processor core for three minutes.
- **Bloated:** an app using more than half of the Mac's memory, or the biggest app when swap is filling up.
- **Draining:** a battery emptying unusually fast, when one app is clearly behind it.

You get a normal macOS notification with buttons, and the menu bar face turns solid until it's over.

## What he can do

- **Stop This Tab:** ends one runaway Chrome tab, and possibly others from the same site. They show a crash page until you reload them.
- **Restart Chrome:** closes Chrome and opens it again with your tabs.
- **Quit App:** asks an app to quit, so it can still offer to save your work.

Unsaved typing in a web page is lost when its tab is stopped or Chrome restarts. Incognito windows don't come back after a restart.

## On his own

Turn on **Look After Chrome While I'm Away** in the gear menu (it is off at first) and he will, without asking:

- **stop** a tab that has been busy for ten minutes, when nobody has touched the Mac for ten minutes. At most three a day.
- **restart Chrome** when nobody has touched the Mac for 15 minutes, and it has been open for 20 hours, or is over the memory limit and has grown by half since it settled in.

He leaves Chrome alone while it plays something or is in a call, and does not restart it during a download or with more than one profile open. He never forces Chrome to close on his own, and never touches other apps. Everything he does is in the panel, and stops and restarts are also announced.

## Install

Needs macOS 13 or later, on Apple Silicon or Intel.

1. Open the `.dmg` and drag Lurch to Applications.
2. Open it.
3. His face appears in the menu bar. If you can't see it, open Lurch again to show the panel; hold Command and drag the icon to move it.
4. Allow notifications. Letting him act on his own also asks for your Downloads folder, to look for unfinished downloads.

Or [build it yourself](docs/development.md).

To remove it, turn off **Open at Login** in the gear menu, quit, and drag the app to the Trash. Its history is in `~/Library/Application Support/Lurch`.

## Privacy

Lurch sends nothing about you or your Mac. Once a day, and when you join a network, he downloads public lists that are the same for everyone, from Google (Chrome versions), Apple (macOS versions) and CISA (flaws under attack). Like any website, they see your internet address. **Look Up Updates Online** in the gear menu turns this off, and with it the update and signed-again checks.

His history stays on your Mac for 90 days and holds program names, numbers and what kind of alert it was, never tab titles, addresses or what a program was told to do. What you allowed is kept with the program's location. Before a Chrome restart he keeps one spare copy of Chrome's own session files, which do contain your tabs, in the same folder. The previous copy goes to the Trash.

## Limits

- Chrome is the only browser he looks after, by design.
- He can't name the tab behind a busy process. Chrome's Window > Task Manager can.
- He judges each process by itself, so many slightly busy ones can add up unnoticed.

[How it works](docs/how-it-works.md) · [Development](docs/development.md) · [Changes](CHANGELOG.md)
