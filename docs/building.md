# Building, demo mode and releases

[Back to the README](../README.md)

You need a Mac with macOS 14 or later and Xcode 15.3 or later (Swift 5.10). It is built and tested
with Xcode 27.

## Build and run

| Command | What it does |
| --- | --- |
| `swift build` | Compiles the package. |
| `swift test` | Runs the unit tests. |
| `scripts/build.sh` | Builds `build/Lappet.app` for this Mac: the app, the Now Playing helper and the icon. |
| `scripts/build.sh --install` | Also copies it to `/Applications` (or `~/Applications` when your account may not write there) and starts it. |
| `scripts/build.sh --universal` | Builds for Apple Silicon and Intel. |
| `scripts/release.sh` | Builds the files of a release. See [Releases](#releases). |
| `open build/Lappet.app --args --demo` | Runs it with sample data. |

Use the app bundle, not `swift run`: the helper, the icon, the translations and the permission
texts live in the bundle.

The app is signed ad-hoc, which is all it needs to run on your Mac. macOS ties the permissions you
grant to the signature, and an ad-hoc signature changes with every build, so after a rebuild macOS
asks again. To keep your permissions across rebuilds, create a code signing certificate in Keychain
Access (Certificate Assistant, Create a Certificate, type Code Signing) and pass its name:

```bash
LAPPET_SIGN_IDENTITY="My Code Signing Cert" scripts/build.sh --install
```

## Demo mode and screenshots

`--demo` fills every workspace with made-up sample data, so you can look around before the app
touches anything of yours. In demo mode Lappet does not read your calendar, Reminders, clipboard,
music, location or Claude Code sessions, makes no network request, asks for no permission at launch and saves nothing
you type. The two settings that change the system (the login item and the system overlay) are
switched off there, and the keep-awake button only changes its look. Two things are still real: the Mirror tile opens the camera if you click it,
and clicking a sample clipboard entry copies that sample text. Quit it from the menu bar icon.

The environment variable `LAPPET_DEMO=1` does the same. The sample content is in
[`Sources/LappetCore/Demo/DemoData.swift`](../Sources/LappetCore/Demo/DemoData.swift). Settings you
change in demo mode go to a throwaway store that is wiped at the next demo launch. A few sample
files for the tray are written to a temporary folder.

`--stage` (or `LAPPET_STAGE=1`) adds a plain backdrop that covers the screen behind the notch, for
clean screenshots. Click the backdrop to quit. `LAPPET_STAGE_COLOR=1E2A44` changes its color.

The images in the README were captured from the real app with:

```bash
scripts/capture.sh
```

That script takes pictures of the screen, so the terminal that runs it needs the Screen Recording
permission. The app itself never asks for it.

`swift scripts/make_button.swift docs/download.svg` redraws the download button.

## Now Playing uses a private Apple framework

macOS has no public way for one app to see what another app is playing. Lappet reads it from
MediaRemote, a private framework. Recent macOS versions only answer Apple's own programs there, so
Lappet starts the system's `/usr/bin/perl` with a small library that asks on its behalf (see
[`Helper/`](../Helper)). This is unsupported by Apple and can stop working with any macOS update. If
it does, the music card says "Now Playing is unavailable" and the rest of the app keeps working.

The brightness indicator reads the display brightness from another private framework,
DisplayServices, with the same caveat.

For these reasons Lappet could not be distributed through the Mac App Store as it is.

## Releases

```bash
scripts/release.sh
```

writes three files to `build/release`: `Lappet-<version>.zip`, the same archive as `Lappet.zip` (so
that `releases/latest/download/Lappet.zip` always points at the newest one) and `SHA256SUMS`, which
`install.sh` verifies. The version is `CFBundleShortVersionString` in `Resources/Info.plist`; raise
it, and `CFBundleVersion`, before each release. The script uploads nothing. It ends by printing the
`gh release create` command.

The release is signed ad-hoc by default. With a paid Apple Developer account the same script signs
with your Developer ID and has Apple notarize the app, which removes the warning for people who
download it in a browser and lets macOS keep the permissions they granted across updates. Save your
account details once (the command asks for them), then build:

```bash
xcrun notarytool store-credentials lappet
```

```bash
LAPPET_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LAPPET_NOTARY_PROFILE=lappet scripts/release.sh
```

Instead of a stored profile you can pass an App Store Connect API key with `LAPPET_NOTARY_KEY` (the
path of the `.p8` file), `LAPPET_NOTARY_KEY_ID` and `LAPPET_NOTARY_ISSUER`. This path has not been
used for a real release yet. After the first notarized build, check each permission prompt once: the
hardened runtime needs the entitlements in `Resources/Lappet.entitlements`.

To try `install.sh` against the files you just built, without touching your Applications folder:

```bash
LAPPET_BASE_URL="file://$PWD/build/release" LAPPET_INSTALL_DIR=/tmp/lappet-test LAPPET_NO_OPEN=1 ./install.sh
```
