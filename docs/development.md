# Development

Needs Xcode 15 or later. There are no other dependencies.

    swift test                  # the rules, in seconds
    scripts/build-app.sh        # dist/Lurch.app
    scripts/check-app.sh        # the built app against a busy process and a throwaway Chrome
    scripts/check-guard.sh      # harmless acted-out attacks, to see that each is noticed
    scripts/check-audit.sh      # network, extension and update alerts, with made-up facts
    scripts/check-admin.sh      # the admin agent, an impostor, and changed files
    scripts/check-gate.sh       # an agent that asks first, tricked in several ways
    scripts/check-scams.sh      # fake pages, pasted tricks and a hijacked Chrome
    scripts/check-bait.sh       # fake keys, read by an agent, a program and nobody in particular
    scripts/check-hands.sh      # freezing agents, putting a project back, and updating himself
    scripts/check-shadow.sh     # how many very short programs of an agent are seen
    scripts/release.sh          # signs, has Apple check it, and makes the disk image to share
    scripts/package.sh          # dist/Lurch-<version>.dmg for sharing

`build-app.sh` makes a test copy called Lurch Test, with the id `app.lurch.mac.test`, so that it can't change the settings or permissions of an installed Lurch. `release.sh` and `package.sh` make the real one.

Set `SIGN_ID` to one of your own signing identities (`security find-identity -v -p codesigning`) when building for yourself, or macOS may ask for permissions again after each build. **Never share that build:** the certificate has your email address in it. `package.sh` signs without an identity and stops if it finds one, or your user name, in the app.

## Layout

- `Sources/LurchCore`: every decision, with no access to the system. Time and samples are passed in, so all of it can be tested.
- `Sources/Lurch/Sentry.swift`: watches programs and startup items; its rules are in `LurchCore/Guard.swift`.
- `Sources/Lurch/Auditor.swift`: the network, extensions and updates; its rules are in `LurchCore/Audit.swift`.
- `Sources/Lurch/Door.swift`, `Office.swift`: the admin agent; its limits are in `LurchCore/Governance.swift`.
- `Sources/Lurch/Gatekeeper.swift`: agents that ask first; its rules are in `LurchCore/Gate.swift`, and the search for a cause in `LurchCore/Trail.swift`.
- `Sources/Lurch/Shadow.swift`: follows agents through process events.
- `Sources/Lurch/TimelineView.swift`: the timeline's window; what it may hold is in `LurchCore/Timeline.swift`.
- `Sources/Lurch/CheckupView.swift`: the Checkup's window and its look at the disk; its rules are in `LurchCore/Checkup.swift`.
- `Sources/Lurch/Engine.swift`: the loop, and what the buttons do.
- `Sources/Lurch/Chrome.swift`, `System.swift`: finding, stopping and restarting; reading processes and memory.
- `Sources/Lurch/PanelView.swift`, `Style.swift`, `Butler.swift`: the look. Everything is drawn in code.

## Rules

- Nothing deletes files outright, scripts included. Overwrite, or use the Trash.
- A security rule needs a test that it fires, and one that it leaves ordinary programs alone. False alarms teach people to ignore the real one.
- A button must do what it says. Try the built app with `check-app.sh`, not only the unit tests.
- No tab titles, addresses or personal paths in the history, logs or source.

## Releasing

Raise the version in `scripts/build-app.sh`, add it to `CHANGELOG.md`, run the tests, and the `check-` scripts (they can run side by side), then `TEAM_ID=yourteam scripts/release.sh`, push the tag, and `scripts/publish.sh <version>`. It needs a paid Apple developer account signed in to Xcode, whose name is then visible in the app's signature. Without one, `package.sh` makes an unsigned disk image that macOS refuses at first.
