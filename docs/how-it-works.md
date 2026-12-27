# How it works

## Suspicious programs

Once a second `Sentry.swift` lists all processes and looks closely at the new ones: path, arguments, parent, and signature. macOS checks the signature of the running program itself, and the answer is remembered until the file changes. A new process starts as a copy of its parent, so it is looked at again for its first five seconds.

The rules are in `Guard.swift`, each with a test. They only judge behaviour; there is no list of known malware.

- Unsigned programs outside temporary folders are listed in the panel under **Programs**, without an alert. Developer tools are often unsigned.
- Programs that Chrome extensions have registered may be started by Chrome.
- A finding is allowed by its kind, program and maker, so allowing one thing does not allow another.
- Startup items are read from the three `LaunchAgents` and `LaunchDaemons` folders every ten seconds. What was there the first time is taken as normal.
- macOS does not show the arguments of programs run by other users or the system.

Blocking programs before they run needs Apple's Endpoint Security permission, which Lurch does not have.

Who signed a program is read from its file, except in folders that macOS asks about (`Guarded` in `Guard.swift`). There he takes what the kernel noted when the program started (`System.signature`), because opening the file would make macOS ask the user. For a startup item there, or a program that was over at once, the maker stays unknown.

## AI agents

`Agents.swift` knows agents by their path or command name. `Sentry.swift` follows each new program up through its parents to the agent that started it, and remembers that, because the parents may end first. Only a program's separate arguments are checked for secret places. A shell's arguments are whole scripts, so they are skipped and the programs the shell starts are checked instead. Programs that need keys to work, such as `ssh`, are left alone.

`Shadow.swift` doesn't wait for the next second. It asks macOS (`kqueue` process events) to say when an agent, or anything it started, starts or becomes another program, and reads the arguments right then. `scripts/check-shadow.sh` measures how many of 200 very short programs that catches.

`Timeline.swift` decides what may be written down about a program, and its tests check that nothing else is. The same thing again within a minute becomes one line with a count. The file, `timeline.json`, can only be read by the user, and keeps at most 5000 lines; those with a secret, a site or an alert stay longest.

`Contacts.swift` remembers where each agent has been, for 30 days. An alert needs all of these: the same running agent went near a secret in the last ten minutes, a program it started (not the agent itself, which always talks to its maker) reaches a place, and that agent has never been there. Neighbouring addresses count as one place. `Sentry.connections` reads the open connections of agents' programs once a second, and twice in the first third of a second.

`Gate.swift` judges an action before it happens. The agent runs `Lurch gate` (a `PreToolUse` hook), which passes the question through Lurch's socket and prints a refusal or nothing; it never prints an approval, so the agent's own rules still count. `Look` reads a shell command the way a shell would: quotes, pipes, `$()`, here-documents, `cd`, `bash -c`. It can't follow variables put together at run time, encoded text, or a script written earlier. `Gatekeeper.swift` holds what waits. The waiting side asks every 0.3 seconds, and a question nobody asks about for five seconds is dropped. If Lurch isn't running the action goes on; if he is closed while one waits, it is refused.

`Trail.swift` looks for the cause: something the agent read in its session that names the same secret or site, or gives orders to AI agents. It opens only files in the agents' own session folders, and only the last 3 MB.

Tools (MCP servers) and hooks are read from the settings files of Claude, Claude Code, Codex, Cursor and Gemini. Those present at the first look count as known.

`Checkup.swift` decides what the Checkup says. It sees the disk through two functions passed in: one lists a folder, the other reads an agent's settings file. A test writes down every file it asks for. `CheckupView.swift` has the real ones and the window.

## The admin agent

`Door.swift` opens a socket that only the same user can reach, and gets the caller's process from macOS. `Sentry.caller` climbs from there to the nearest agent and checks its signature. A script such as Gemini can't be appointed, because its signature is the one of Node. `Governance.swift` holds the limits and is tested; `Office.swift` applies them and keeps the log.

## The network, extensions and updates

`Auditor.swift` reads the facts and `Audit.swift` judges them, each rule with a test. How the Mac was set up at the first look counts as normal for DNS, the hosts file and extensions. Extra certificates and proxies are reported even then.

- **Signed again:** Lurch follows macOS's own verdict on a connection, then looks at the authority at the top of the chain. If macOS trusts it but it isn't one of the built-in ones, something in between opened the connection.
- **Router:** the hardware address behind the router's address is compared for as long as the Mac keeps the same address. A new network starts over.
- **Extensions** are read from Chrome's preferences, for all profiles.
- **Updates** come from Google's version history, counting only versions given to everyone, Apple's update list, and CISA's Known Exploited Vulnerabilities, counting only recent flaws added in the last 30 days.

## Scams

The rules are in `Scams.swift`, the looking in `Scout.swift`. A page is fake when its address has a company's name, or something that looks like it, in a place the company doesn't own: `facebook-login.example`, `facebook.com.appeal.example`. The addresses come from the end of Chrome's session file, a few seconds after a page opens, and from its history, which also has the titles. Both are only read. Copied text is looked at when a browser is in front, and never if macOS would ask first. Chrome doesn't let other apps open its settings, so for those Lurch says where to click.

`scripts/check-scams.sh` plays all of it on a throwaway Chrome.

## Busy and bloated apps

Every 30 seconds Lurch reads the list of processes with `ps`, and each one's memory from the system.

## Busy processes

The processor time a process has used in total is compared with three minutes ago. That gives a true average, where the percentage `ps` prints is only a fading estimate. At 50% of one core an episode starts and you are told once, then every 30 minutes until it falls below 35% or the process ends. **Ignore** silences that episode.

- After sleep, measuring starts over, so a gap is never averaged in.
- WindowServer, which draws the screen, gets a limit of 90%.
- Chrome is left alone for ten minutes after it opens, while it loads its tabs.
- A process is known by its number and start time, because macOS reuses numbers. Both are checked again before anything is stopped.

## Memory

Memory is counted the way Activity Monitor does it, including compressed and swapped parts. The more common "resident" figure misses most of a bloated Chrome. All of an app's processes are added together.

An app is reported above half of the Mac's memory, twice in a row. When swap passes half the size of the memory, the biggest app is reported from a fifth. You are told again only when it has grown by another quarter, or a day later. That is remembered when Lurch is closed.

Ten minutes after Chrome opens, its size is noted. If it is later reported at less than a quarter above that, a restart would only bring it back to the same size, so you are advised to close tabs instead.

## Battery

Every look reads what the battery is supplying. Averaged over ten minutes, if a full battery would last less than 3.5 hours at that rate and one app uses at least half a core and 1.5 times as much as the next, you are told once until the Mac is plugged in.

## On his own

What he settles himself about programs and agents is in `Autonomy.swift`. The rules for Chrome are in `RestartPolicy.swift`, each with a test. Everything is checked again right before he acts. Growth is measured against Chrome's settled size, so many tabs that are simply big don't cause one restart after another.

## Restarting Chrome

1. Chrome gets a normal quit signal. Killing it outright would lose the tabs.
2. After 20 seconds without an answer it is forced, and may then ask to restore the tabs. On his own Lurch waits a minute and then gives up instead.
3. It is opened with `--restore-last-session` and with the profile named, which skips the "Who's using Chrome?" screen.

Copies of Chrome that other tools start with their own data folder are never touched. Chrome keeps the file of a running download open, so he asks macOS which files Chrome has open. That needs no permission and works for any download folder. If he can't tell, he does not restart Chrome on his own.

## Settings without a switch

    defaults write app.lurch.mac cpuLimit -float 70

- `cpuLimit`: percent of one core (50)
- `window`: seconds to average over (180)
- `every`: seconds between looks (30)
- `appShare`: part of the memory one app may use, 0 to 1 (0.5)

Quit and reopen Lurch afterwards.

## Freezing, undoing and updating

`Freezer.swift` sends SIGSTOP to every agent and everything below it, and looks again until nobody new turns up. The shells an agent was typed into are stopped first and released last: a shell that notices its program was stopped takes the terminal back, and the agent would then hang. Who is frozen is written down before anyone is stopped.

`Copies.swift` and `Keeper.swift` copy a project with `clonefile`, which shares the space with the original on an APFS disk. Going back compares the copy with the project, moves what is new or in the way aside, and puts each changed file in place with one rename. Then it compares again and says what is still different.

`Updater.swift` copies the new app beside the old one, checks that copy (Developer ID, the maker's team, notarized, all architectures, and the version in its signed Info.plist), and swaps the two with `renamex_np`. `scripts/check-hands.sh` tries it with a changed app, one signed by someone else, an old one under a new name, and half a download.
