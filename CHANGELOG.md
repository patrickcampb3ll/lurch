# Changes

## 0.18

- **Checkup**, in the gear menu: what an AI agent on this Mac could reach. The kinds of keys and sign-ins, .env files in your projects, each agent's tools and hooks, and settings that switch its permission questions off, each with a line on what to do about it. He searches Documents and Desktop only when you press the button for it. He goes by names, places and agent settings, and never opens a secret.
- The timeline notes when an agent's program is pointed at an .env file. He tells you only when a program is about to send one out.

## 0.17.2

- Fewer questions from macOS. Lurch never asks for your Downloads folder any more, and asks for Documents and Desktop only when you turn on **Undo What an Agent Did**, not later when an agent starts.
- When a program runs from Documents, Desktop, Downloads, iCloud Drive or another disk, he asks macOS who signed it instead of opening its file, which made macOS ask you.
- He notices a running Chrome download in any folder, not only in Downloads.
- A call or video in another Chrome, such as one that a tool started, no longer keeps him from looking after yours.
- Undo no longer copies projects that are in Downloads.
- **Show Me** on alerts about Chrome's settings shows what to do. The steps stay on the screen above Chrome, with the address of the right page to copy, and Chrome opens in the profile it is about. Before, the steps vanished when Chrome came forward.
- The gear menu says **Pay for Lurch, $19…**.

## 0.17.1

- When Lurch restarts Chrome on his own and Chrome was in front, it comes back in front. Before, another app was left there.

## 0.17

- Recommends a restart when the Mac has been on for more than seven days. The panel shows how long it has been.

## 0.16

- **Set Out Bait**, in the gear menu: two fake keys where thieves look. When anything reads one, he tells you, and says which AI agent or program it was if he can. Off until you turn it on.
- **Freeze Agents** is a button on that alert.
- **Is This a Scam?**, in the gear menu: paste a message, email or link, and he names the tricks he sees in it. Nothing is opened, kept or sent.
- Command-C, V, A and W work in his windows.

## 0.15

- **Check for Updates** in the gear menu looks for a newer Lurch right away.
- When one of the public lists doesn't answer, he asks for that one again within the hour instead of the next day.

## 0.14

- Lurch wears dark glasses and a long black coat, in the panel, the app icon and the menu bar.
- **Sice It, $19…** in the gear menu opens PayPal, for whoever wants to pay for him.

## 0.13

- **Freeze All Agents**, in the gear menu: every AI agent and all it started stand still at once, without losing their work. **Let Go** in the panel lets them go on.
- **Undo What an Agent Did**: Lurch copies a project when an agent starts working in it, and can put it back as it was. How it was before is kept too, so you can undo the undo. Off until you turn it on in its window.
- **Update**: from this version on, Lurch can update himself with one click. He only accepts a newer version that was signed by his maker and checked by Apple.

## 0.12

- **Watch for Scams**, for whoever you look after. On at first, and in the gear menu to turn off.
  - Fake Facebook, bank and other sign-in pages in Chrome, with a button that leads to the real place to secure the account.
  - Fake virus warnings with a number to call.
  - "Paste this" tricks: commands and scripts copied from a web page. With **Act on His Own**, a command that hides what it does is taken off the clipboard at once.
  - Chrome taken over: another search engine, start page or new tab page, extra search bars, sites that may send notifications, forced settings, or Chrome's own warnings switched off.
  - Remote control apps such as AnyDesk and TeamViewer, which phone scammers ask for.
- Tells you when any program goes for the files that keep you signed in to Chrome, not only when an agent does.
- Reads names of store extensions properly.

## 0.11

- Alerts are one short line. Click one for the details and the other buttons.
- **Act on His Own** (was: Look After Chrome While I'm Away) now also stops fakes of macOS programs, fake password windows and keychain copying, and refuses an agent that a page told to send out your secrets. He tells you afterwards, and **Allow** beside it lets it run next time.
- With it on, programs an agent builds and tries out, and startup items from known makers, are noted without ringing.

## 0.10

- Ask Me First: Claude Code and Codex can ask Lurch before they act. Ordinary work goes on; sending or opening your secrets, running code straight from the internet, and meddling with Lurch wait for your answer. Off until you switch it on in the gear menu.
- Lurch tells you when an agent's question to him is taken out of its settings.
- Alerts name the likely cause: the page or file the agent read just before, found in its own session record on this Mac.
- A long panel scrolls.
- Secret places are recognised however their capitals are written: `~/.SSH` was missed.
- Switches meant for tests no longer count when they are in the saved settings.

## 0.9

- Warns when an agent goes near a secret and a program it started then contacts a place that agent has never been: the shape of a theft.
- The timeline shows the addresses agents and their programs were really connected to.
- Does less repeated work when nothing changes.

## 0.8

- What Your Agents Did: a timeline of the programs each AI agent ran, the secrets it went near, the sites its commands named, and what Lurch said about it. Kept on this Mac for a week, without the commands themselves.
- `Lurch ctl timeline` for the admin agent.

## 0.7

- Follows AI agents the moment they start something, so programs that last only a few milliseconds are seen too: 199 and 200 out of 200 in two test runs.
- Tells you when a newer Lurch is out.

## 0.6

- Admin Agent: put one signed AI agent in charge of Lurch from the gear menu. It can read the alerts, allow and stop through `Lurch ctl`.
- Governance: its signature is checked on every request, big decisions wait for you, it can't judge its own doings or change its limits, and every decision is in a log that shows when it was changed.
- Lurch notices when another program writes in his files, and puts them back.
- Faster at spotting what agents start.

## 0.5

- Watches AI agents such as Claude Code, Codex, Cursor and Gemini: which are here, and what they start.
- Warns when a program started by an agent goes for SSH keys, cloud keys, saved passwords or the keychain, and when an agent's list of tools or hooks changes.
- Every other warning about a program says which agent started it, if one did.
- Open source under the MIT licence.

## 0.4

- Warns when someone may be reading your connections: a secure connection signed by an unknown authority, extra trusted certificates, proxies, another device answering as your router, changed DNS, and redirected websites.
- Warns about Chrome extensions that are new and can read every page, that gain powers, or that did not come from the store.
- Warns when Chrome or macOS is behind on updates, and says so when attackers are using new flaws in them. Also when Gatekeeper, System Integrity Protection or automatic security updates are off.
- Lurch now goes online once a day, and when you join a network, to fetch public lists. Look Up Updates Online turns that off.
- He no longer slows Chrome tabs down, and only acts on Chrome while you are away.

## 0.3

- Watches every program that starts, and reports those that behave like malware: unknown programs in temporary folders, impostors, changed programs, shells started by Chrome or documents, fake password windows, keychain theft, code run straight from a download, and new startup items.
- Allow, Stop It and Show in Finder.
- Programs at the top of the panel, with the unsigned ones listed.

## 0.2.1

- The icon no longer starts out hidden behind the notch when the menu bar is full. Opening the app again shows the panel.

## 0.2

- Look After Chrome on His Own: slows or stops runaway tabs and restarts Chrome when it is safe. Replaces the daily restart switch.
- Says when restarting Chrome won't help, and what will.
- Remembers what he has told you and what you ignored.
- Warns when one app is draining the battery, and shows the battery's rate.
- Repeats within an hour count as one alert in the weekly tally.
- The daily restart now waits for 15 minutes away, not 30, because many Macs were asleep by then.
- Better ears.

## 0.1

First version: alerts for busy processes and bloated apps, Stop This Tab, Restart Chrome, Quit App, an optional daily Chrome restart, and a seven-day tally.
