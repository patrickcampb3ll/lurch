<p align="center"><img src="docs/images/icon.png" width="112" alt="Lurch"></p>
<h1 align="center">Lurch</h1>
<p align="center">Security for a Mac with AI on it.<br>
<a href="https://paypal.me/patrickcampb3ll/19USD"><b>Sice it, $19</b></a> · <a href="https://github.com/patrickcampb3ll/lurch/releases/latest/download/Lurch.dmg">I'm a brokey, moe, $0</a> · <a href="https://lurch-mac.web.app">Website</a> · <a href="docs/guide.md">Full guide</a></p>
<p align="center"><img src="docs/images/panel-alert.png" width="330" alt="Lurch's panel: Claude Code wants to send out your SSH keys. The buttons are Allow Once and Refuse."></p>

Lurch sits in your menu bar and watches the programs, AI agents and network on your Mac. When something looks wrong, he tells you in one line, with a button to deal with it.

## What he watches

- **AI agents.** See what Claude Code, Codex, Cursor and Gemini run, and which secrets they go near. With **Ask Me First**, Claude Code waits for your answer before it opens or sends out your keys. Codex support is built but hasn't been tried with a real Codex.
- **Scams.** Fake sign-in pages, fake virus warnings, "paste this" tricks, remote control apps, and a Chrome that was taken over.
- **Bait.** Fake keys next to your real ones, so he hears it when something goes looking. Off until you turn it on.
- **Messages you aren't sure about.** Paste one, and he names the tricks he sees in it.
- **Programs.** Fakes of macOS programs, unsigned programs from odd places, fake password windows, and new startup items.
- **The network.** Someone posing as your router or reading your secure connections.
- **Missing updates and risky Chrome extensions.**
- **What wears the Mac out.** Runaway tabs, bloated apps, a battery draining too fast, and more than a week without a restart.

**Freeze All Agents** makes every agent stand still until you let it go. **Undo What an Agent Did** puts a project back as it was before the agent worked in it, once you've turned that on.

With **Act on His Own** he stops the clear cases himself. It's off until you turn it on.

## What he can't do

He adds to the protection built into macOS and doesn't replace it. He sees a program just after it starts, not before. He watches web pages only in Chrome, by address and title. A well-disguised attack can get past him. [All the limits](docs/guide.md#limits)

## Install

For macOS 13 or later, Apple silicon or Intel. Notarized by Apple.

1. Open [Lurch.dmg](https://github.com/patrickcampb3ll/lurch/releases/latest/download/Lurch.dmg) and drag Lurch to Applications.
2. Open it and allow notifications. His face appears in the menu bar.

To remove him, turn off **Set Out Bait** if you used it and **Open at Login** in the gear menu, quit, and drag the app to the Trash. His history is in `~/Library/Application Support/Lurch`.

## Privacy

No account, no tracking, and nothing about you leaves your Mac. He downloads public security lists from Google, Apple, CISA and GitHub, and you can turn that off. [Exactly what he reads and keeps](docs/guide.md#privacy)

## Help build him

Accepted pull requests will earn a share of what the company makes, once Lurch LLC is formed: [how it works](estate/README.md).

[How it works](docs/how-it-works.md) · [Development](docs/development.md) · [Changes](CHANGELOG.md) · MIT licence
