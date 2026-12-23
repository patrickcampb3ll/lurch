# Development

Needs Xcode 15 or later. There are no other dependencies.

    swift test                  # the rules, in seconds
    scripts/build-app.sh        # dist/Lurch.app
    scripts/check-app.sh        # the built app against a busy process and a throwaway Chrome
    scripts/check-guard.sh      # harmless acted-out attacks, to see that each is noticed
    scripts/package.sh          # dist/Lurch-<version>.dmg for sharing

Set `SIGN_ID` to one of your own signing identities (`security find-identity -v -p codesigning`) when building for yourself, or macOS may ask for permissions again after each build. **Never share that build:** the certificate has your email address in it. `package.sh` signs without an identity and stops if it finds one, or your user name, in the app.

## Layout

- `Sources/LurchCore`: every decision, with no access to the system. Time and samples are passed in, so all of it can be tested.
- `Sources/Lurch/Sentry.swift`: watches programs and startup items; its rules are in `LurchCore/Guard.swift`.
- `Sources/Lurch/Engine.swift`: the loop, and what the buttons do.
- `Sources/Lurch/Chrome.swift`, `System.swift`: finding, stopping and restarting; reading processes and memory.
- `Sources/Lurch/PanelView.swift`, `Style.swift`, `Butler.swift`: the look. Everything is drawn in code.

## Rules

- Nothing deletes files outright, scripts included. Overwrite, or use the Trash.
- A security rule needs a test that it fires, and one that it leaves ordinary programs alone. False alarms teach people to ignore the real one.
- A button must do what it says. Try the built app with `check-app.sh`, not only the unit tests.
- No tab titles, addresses or personal paths in the history, logs or source.

## Releasing

Raise the version in `scripts/build-app.sh`, add it to `CHANGELOG.md`, run the tests, `check-app.sh` and `check-guard.sh`, then `package.sh`. A build that opens without the Privacy & Security step needs a paid Apple developer account and notarization, which the scripts don't do yet.
