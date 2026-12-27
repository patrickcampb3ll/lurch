# The full guide

Everything Lurch watches, what he can do, and what he can't. For how it's built, see [How it works](how-it-works.md).

## Suspicious programs

Every second Lurch looks at what has started, who signed it, and what started it. He tells you about:

- **An unknown program** running from a temporary or download folder.
- **An impostor** with the name of a part of macOS that Apple didn't make.
- **A program that was changed** after it was signed.
- **Chrome, or a mail or document app, starting a shell or script**, which is what a web page or document breaking out looks like.
- **A fake password window**, or something copying your keychain.
- **Code run straight from a download**, the way "paste this into Terminal" scams work.
- **Anything new that starts by itself** when you log in.

**Allow** means he won't mention that same thing again. **Stop It** ends the program and whatever it started. He stops one by himself only with [Act on His Own](#on-his-own) turned on, and only in clear cases.

**What this is not:** a replacement for the protection built into macOS, so leave that on. Lurch sees a program just after it starts and can't block it beforehand. Something no agent started that is over in less than a second can slip past, and so can malware that behaves like an ordinary signed app. He doesn't look inside web pages or check files for malware.

## AI agents

Agents such as Claude Code, Codex, Cursor and Gemini run programs on your Mac with your permissions, and a web page or file they read can trick them. The panel shows which are here and what they started. Lurch tells you when:

- **a program an agent started goes for your secrets**: SSH keys, cloud keys, the keychain, or the passwords and sign-ins saved in Chrome.
- **it went near a secret, and a program it started then contacts a new place** within ten minutes. That is what a theft looks like.
- **an agent is given a new tool**, or one is changed, including commands it runs by itself. Malware can hide there, because the agent will run it for you.

He sees what an agent starts, not what it reads or thinks by itself. macOS tells him the moment an agent starts something, so he sees nearly everything, even programs that last a few milliseconds. On a very busy Mac one can still slip past.

### Ask me first

Everything above is noticed as it happens. In the gear menu, **Ask Me First** goes a step further: the agent asks Lurch before each action, and waits. Ordinary work goes on without a noticeable delay. These need your answer in the panel:

- opening your secrets, or sending them out
- running code straight from the internet
- contacting a new place soon after going near a secret
- changing or ending Lurch
- changing the agent's own settings, which could switch the question off

No answer within five minutes means no. **Allow Once** also covers the same thing in that session for ten minutes. The agent's own permission questions stay as they are.

It is off until you switch it on, because it adds one entry to the agent's own settings (`~/.claude/settings.json`, `~/.codex/hooks.json`). Nothing else in there is changed, switching it off takes the entry out, and Lurch tells you if something else removes it. In Codex you must also type `/hooks` and trust the entry; it hasn't been tried with a real Codex yet. Cursor and Gemini aren't covered yet. Claude Code's mode that skips all permission questions hasn't been tried.

It stops an agent that was tricked, not a determined attacker: a command that is disguised well enough gets past, and when Lurch isn't running the agent simply goes on.

### Who whispered to it

When an agent does something odd, Lurch looks in its session record on your Mac for the page or file it read just before that mentions the same thing, and names it in the alert. It is a good guess, not proof. **Look for the Cause in Its Session** turns it off.

### What your agents did

Choose **What Your Agents Did** in the gear menu for a timeline of every program an agent started: when, in which folder, which secrets it went near, which sites its commands named, and what Lurch said about it. If an agent was tricked, this is where to look.

![The timeline](images/timeline.png)

Commands are never written down, because they can hold passwords. He keeps the program's name, a word such as `commit` or the name of a script, and the site's name without the rest of the address. Sites are read from commands such as `curl`, `git` and `ssh`. For everything else he notes the addresses a program was connected to. A connection that lasts a few milliseconds can be missed, and so can a theft through a place the agent already uses, such as GitHub.

An .env file counts as a secret in the timeline when a program is pointed at one. Agents read those all day for good reasons, so he only tells you when a program such as `curl` or `scp` is about to send one out. **Ask Me First** doesn't ask about them. Text handed on through a pipe, as in `cat .env | curl …`, and a whole folder that holds one aren't recognised.

### Checkup

Choose **Checkup** in the gear menu to see what an AI agent on this Mac could reach. He looks when you open it, not before. He searches Documents and Desktop only after you press **Also Look in Desktop and Documents** at the top of the window, and macOS then asks you about each. He never searches Downloads. It shows:

- **Secrets within reach:** private SSH keys, Amazon and Google cloud keys, GitHub's sign-in, `.netrc`, `.gnupg`, Chrome's password and sign-in files, and .env files in your projects.
- **Tools and hooks** in the settings of Claude, Claude Code, Codex, Cursor and Gemini.
- **Permission questions** that the settings of Claude Code, Codex or Gemini switch off, hand to another AI, or skip for any command.

Each line says what you can do about it. **Copy Summary** copies counts only, without names of files, projects, tools or agents.

He goes by names, places and settings, so some things stay unknown:

- He can't tell whether a key has a passphrase or still works, or whether Chrome has any passwords saved.
- An SSH key counts when it is named like one (`id_…`, `.pem`, `.key`) or has a `.pub` file beside it. Another name is missed.
- A mode chosen on the command line can't be seen, and settings inside a project aren't read. Newer versions of Claude Code may start in a mode where another AI answers most questions, also when the settings say nothing.
- Permission settings of Cursor and the Claude app aren't read.
- .env files are looked for in Git projects in your home folder, up to five folders down and six more inside a project. Hidden folders, `Library`, `node_modules`, build folders, Music, Movies and Pictures are skipped, and so are templates such as `.env.example`. The search stops after 300,000 files or about 20 seconds, and the window says so.
- His own bait is left out.
- Agent settings or key folders that are only links into Documents, Desktop, Downloads or iCloud Drive aren't read, because macOS would ask. The window says which.

### Set out bait

**Set Out Bait** in the gear menu puts two fake keys where thieves look: one in `~/.ssh` and one in `~/.aws`. They open nothing. Their names and contents are different on every Mac, and `ssh` and `aws` never open them by themselves. When something reads one, Lurch tells you, usually within three seconds.

macOS notes that a file was read, but not by whom. Lurch gives a name when he saw a program pointed at the file or the folder it is in, or when the session record of Claude Code or Codex names it. Otherwise he says that he doesn't know. **Freeze Agents** on the alert makes every agent stand still while you look.

- Backup programs, SSH apps and a search through your whole home folder can read the bait too.
- After an alert he stays quiet about the same reader for ten minutes, and all unknown readers count as one.
- He tells you after it was read, so a thief may have your real keys as well. If it wasn't you, replace them.
- A copy made without reading, as Finder makes, isn't seen unless an agent's command names the file.
- A thief who knows Lurch can find the places in Lurch's own files.
- Turning it off moves the bait to the Trash. Do that before you remove Lurch. A file you changed yourself stays.

### Freeze all agents

**Freeze All Agents** in the gear menu stops every agent and everything it started, right where they are. Nothing is lost, and **Let Go** in the panel lets them go on. The terminal window an agent runs in stands still too.

- A long freeze can break off what they were doing over the internet.
- What an agent handed over to something else, such as a job on another computer, goes on.
- An agent you open afterwards isn't frozen.
- Quitting Lurch lets them go. If he crashes they stay frozen, and he remembers them when you open him again.

### Undo what an agent did

Choose **Undo What an Agent Did** in the gear menu and turn it on. From then on Lurch copies a project when an agent starts working in it, and every four hours while it goes on. When you turn it on, macOS asks whether Lurch may open your Documents and Desktop folders, because projects are often there.

**Go Back** first says how much has changed since the copy. Then he freezes the agents, copies the project as it is now, and puts the old one back. That also undoes what you changed there yourself in the meantime. Files that weren't in the copy go to the Trash.

- A project is a folder in your home folder with a Git project in it. Other folders aren't copied, nor is anything in Downloads.
- The copy is made a moment after the agent starts, so something it changes in its first second may already be in it.
- Only files come back. What an agent sent, published or changed in a database stays that way.
- He keeps five copies of each project for a week, then moves them to the Trash. They share their space with the originals, so they take little room at first. Nothing is copied with less than 10 GB free, or from a project with more than 200,000 files.
- The copies hold everything in the project, also keys and passwords in it. Other users of the Mac can't open them, and they are left out of Time Machine. Programs running as you can.

## An agent in charge

You can put one AI agent in charge of Lurch: gear menu > **Admin Agent**. It must be signed by its maker; Claude Code is, for example. It works with him through the command line:

    /Applications/Lurch.app/Contents/MacOS/Lurch ctl help

**What it may do.** It reads the open alerts, and asks to allow or stop something, with a reason. You see its wish and its reason on the alert, and you decide. With **Let It Make Small Decisions** it may by itself:

- stop unsigned programs in temporary folders, impostors, fake password windows, code run straight from a download, and scripts started by Chrome or a document;
- allow unsigned programs in temporary folders, code run straight from a download, and update reminders.

That is at most ten a day. Everything else still comes to you.

**What it can never do.** Decide about something it started itself, about agents' tools, or about Lurch himself. Appoint another agent, widen its own limits, or change the log.

**How that is kept.** macOS tells Lurch which program is asking, and he checks its signature and maker every time, so a program that only borrows the name is refused. Each line of the log holds a fingerprint of the one before, so a changed or missing line shows. While he runs, he puts back his own files if something else writes in them.

**What this doesn't stop.** Malware that already runs as you could start the real agent and talk it into something, which is why the limits exist. It could also change Lurch's files while he isn't running.

## Who may be listening

Lurch checks how the Mac is connected every 15 seconds, and tells you when:

- **a secure connection was opened and signed again** by an authority that didn't come with macOS. He looks when you join a network.
- **an extra certificate is trusted**, or your web traffic goes through a **proxy**.
- **another device answers as your router** while you stay connected.
- your **DNS** servers or the **hosts file** change, which can lead you to fake sites.

Work networks, VPNs and ad blockers do some of these on purpose; choose **Allow** for those. An attack with a certificate your Mac doesn't trust is stopped by the browser itself, so he doesn't report it.

## Scams

Most hijacked accounts aren't hacked. Someone is tricked. **Watch for Scams** looks for the usual ways:

- **A fake sign-in page** for Facebook, a bank, Apple and others, judged by its address. **Secure My Account** opens the real company's page.
- **A fake virus warning** with a phone number.
- **"Copy and paste this":** a command for Terminal, or a script that would use your Facebook while you're signed in.
- **Chrome taken over:** a different search engine, start page or new tab page, an extension that brings its own search bar, a site that may now send notifications, or settings forced on Chrome.
- **A remote control app** starting. Phone scammers ask for one; your bank never does.
- **A program that goes for the files that keep you signed in.**

Pages and settings are watched in Chrome only; copied text also in Safari and other browsers. A warning can come a few seconds after the page opens. He goes by the address and title and doesn't look inside pages, so he can't see a trap on facebook.com itself, or a fake page whose address gives nothing away. Incognito windows are left alone.

### Is this a scam?

Choose **Is This a Scam?** in the gear menu and paste a message, email or link. He names the tricks he sees: a link that isn't the company's, gift cards, a request for a code, a hurry, a "new number", a command for Terminal, and others. One clear trick, or two smaller ones, and he says it looks like a scam.

He never says that something is safe, because a clever message gives nothing away. He reads English, goes by the words and addresses in the text, and doesn't open links or look inside pictures and attachments. What you paste is forgotten when you close the window.

## Chrome extensions

He tells you when a new extension can read every page, when one gains powers after an update, and when one didn't come from the Chrome Web Store. He judges what an extension is allowed to do, not what it does.

## Missing updates

Once a day he compares your Chrome and macOS with the newest versions, and with the public list of flaws that attackers are using. Nobody can warn about a flaw that is still unknown, but being up to date the day a fix comes out closes most of the gap. He also tells you when Gatekeeper, System Integrity Protection or automatic security updates are off.

**Check for Updates** in the gear menu looks right away, also when **Look Up Updates Online** is off. **Update** beside "There is a newer Lurch" downloads the new version from GitHub, checks that it was signed by Lurch's maker and checked by Apple, and that it really is newer. Then the two change places, the old one goes to the Trash, and the new one opens. If anything is wrong, the old one stays.

## What wears the Mac out

- **Busy:** a process that averages half a processor core for three minutes.
- **Bloated:** an app using more than half of the Mac's memory, or the biggest app when swap is filling up.
- **Draining:** a battery emptying unusually fast, when one app is clearly behind it.
- **On too long:** more than seven days since the last restart, counting sleep. He recommends one and never restarts the Mac himself. **Ignore** reminds you again in three days.

You get a normal macOS notification with buttons, and the menu bar face turns solid until it's over.

## What he can do

- **Stop This Tab:** ends one runaway Chrome tab, and possibly others from the same site. They show a crash page until you reload them.
- **Restart Chrome:** closes Chrome and opens it again with your tabs.
- **Quit App:** asks an app to quit, so it can still offer to save your work.

Unsaved typing in a web page is lost when its tab is stopped or Chrome restarts. Incognito windows don't come back after a restart.

## On his own

Turn on **Act on His Own** in the gear menu (it is off at first) and he will, without asking:

- **stop clear attacks:** a program posing as part of macOS, a fake password window, or something copying your keychain. **Allow** beside it in the panel lets it run next time.
- **refuse an agent** that wants to send out your secrets right after reading a page that gives orders to AI agents. This needs **Ask Me First**.
- **stay quiet** about unsigned programs an agent builds and tries out, and about new startup items from known makers. They are only noted, so a bad program that a tricked agent starts from a temporary folder no longer rings by itself.
- **stop** a tab that has been busy for ten minutes, when nobody has touched the Mac for ten minutes. At most three a day.
- **restart Chrome** when nobody has touched the Mac for 15 minutes, and it has been open for 20 hours, or is over the memory limit and has grown by half since it settled in.

He leaves Chrome alone while it plays something or is in a call, and does not restart it during a download or with more than one profile open. He never forces Chrome to close on his own, and never quits other apps. Everything he does is in the panel, and stops and restarts are also announced.

## Privacy

Lurch sends nothing about you or your Mac. Once a day, and when you join a network, he downloads public lists that are the same for everyone, from Google (Chrome versions), Apple (macOS versions), CISA (flaws under attack) and GitHub (the newest Lurch). Like any website, they see your internet address. **Look Up Updates Online** in the gear menu turns this off, and with it the update and signed-again checks.

His history stays on your Mac for 90 days and holds program names, numbers and what kind of alert it was, never tab titles, addresses or what a program was told to do. The timeline of your agents is kept for a week, and **Clear** empties it. The places each agent has been are kept for 30 days. What you allowed is kept with the program's location. Before a Chrome restart he keeps one spare copy of Chrome's own session files, which do contain your tabs, in the same folder. The previous copy goes to the Trash.

With **Ask Me First**, he is told what the agent wants to do, decides on this Mac, and forgets it; only the kind of action goes into his history. To find a likely cause he reads the end of the agent's session record. The alert names the page or file, and nothing from the record is kept or sent.

For **Watch for Scams** he reads the addresses and titles of pages Chrome has just opened, and what you copy in a browser, compares them on this Mac and forgets them. Text that a password manager marks as secret is never read. Sites that may send notifications, and pages you allow, are kept only as fingerprints; your search engine and start page are kept by name.

He also reads the settings files of those agents, to see their tools. He keeps the name of each tool and of the program it runs, and a fingerprint to notice changes, never the keys that may be in there.

For the **Checkup** he lists folders and reads the settings files of your agents. He never opens a secret or an .env file, not even the first bytes. What he finds stays in the window until you quit Lurch; it isn't written down or sent. He only remembers that you have opened it, and whether you told him to look in Documents and Desktop. After that he looks there each time you open it.

With **Set Out Bait** he keeps where his fake keys are, and when one is read he looks in the last minutes of your agents' session records for its name. What you paste in **Is This a Scam?** stays in that window and is never written down.

With **Undo What an Agent Did** he keeps copies of your projects on this Mac, as described [above](#undo-what-an-agent-did). It is off until you turn it on.

## Limits

- Chrome is the only browser he looks after, by design.
- He can't name the tab behind a busy process. Chrome's Window > Task Manager can.
- He judges each process by itself, so many slightly busy ones can add up unnoticed.
