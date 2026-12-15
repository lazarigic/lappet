<img src="docs/icon.png" width="128" height="128" alt="Lappet app icon">

# Lappet

A small Mac app that puts a panel in the space around the MacBook notch: music controls, today's
meetings, a file tray, clipboard history, notes, tasks and timers, Pomodoro included. Move the
pointer to the notch and it opens; move away and it folds back.

![Lappet opening and switching through its five workspaces, with sample data](docs/demo.gif)

Lappet is one of a small set of free Mac productivity tools that
[Lazar Igić](https://lazarigic.com) built for his own use and shares as they are. The other one is
[Kilter](https://github.com/lazarigic/kilter), a keyboard window arranger.

It is open source (MIT): run it as it is or change it into your own tool, by hand or with a coding
agent. [AGENTS.md](AGENTS.md) has the code map and step-by-step recipes for the usual changes.

## Try it in two minutes

You need a Mac with macOS 14 or later and Xcode 15.3 or later.

```bash
git clone https://github.com/lazarigic/lappet.git
cd lappet
scripts/build.sh
open build/Lappet.app --args --demo
```

`--demo` fills every workspace with made-up sample data, so you can look around before the app
touches anything of yours. In demo mode Lappet does not read your calendar, Reminders, clipboard,
music or location, makes no network request, asks for no permission at launch and saves nothing
you type. The two settings that change the system (the login item and the system overlay) are
switched off there. Two things are still real: the Mirror tile opens the camera if you click it,
and clicking a sample clipboard entry copies that sample text. Quit it from the menu bar icon.

When you want to use it for real:

```bash
scripts/build.sh --install
```

That copies the app to `/Applications` (or to `~/Applications` when your account may not write
there) and starts it.

## What it does

### Home

![Home workspace](docs/home.png)

* **Now playing.** Title, artist, artwork, a progress bar you can drag, and previous, play/pause
  and next. Works with any app that reports to the system's Now Playing (Music, Spotify,
  browsers).
* **Today.** The rest of today's events from the Calendar app, with a green button that joins the
  call when the event has a Google Meet, Zoom, Teams or Webex link. Current weather beside the
  date, and the next hours when the day is free.
* **Mirror.** A live camera preview to check how you look before a call.

### Pomodoro and timers

![Timer workspace with a Pomodoro focus round running](docs/timer.png)

* **Pomodoro.** 25 minutes of focus, then a 5 minute break, with a 15 minute break after the
  fourth round. The ring shows the time left and the dots show which round you are in; you can
  pause, skip ahead or start over. Fold the panel away and the time left shows beside the notch
  (if another timer ends sooner, that one shows first). When a round ends the panel opens with a
  sound and offers to start the next one, so a break begins when you say so.
* **Timers.** Countdowns for everything else, several at once. When one ends the panel opens the
  same way and offers to repeat it.

### Tray

![Tray workspace](docs/tray.png)

Drag files onto the notch and they wait there until you need them. Drag them out anywhere, send
them with AirDrop, or convert them: images to JPG, PNG, HEIC or PDF, video to MP4 or to M4A
(sound only), audio to M4A.
The tray keeps references to the files, not copies.

### Clipboard

![Clipboard workspace](docs/clipboard.png)

The last 40 pieces of text you copied. Click one to copy it again. Entries that password managers
mark as secret are skipped. You can turn the history off in Settings.

### Notes

![Notes workspace](docs/notes.png)

A few quick notes and a task list. Tasks stay on the Mac until you connect Reminders; after that
they live in a Reminders list named Lappet, so they also show up on your other devices when your
Reminders sync through iCloud. If you already have a list with that name, Lappet uses it.

### Beside the closed notch

While the panel is closed, small live indicators appear on both sides of the notch: the artwork and
level bars of what is playing, the time left on a timer, volume and brightness when you change
them, headphones when they connect, the charger when you plug it in, and a countdown when a meeting
starts in less than ten minutes. Each can be turned off in Settings.

### Controls

* Hover over the notch to open it, or click it if you choose "On click" in Settings.
* Two-finger swipe on the closed notch: left or right changes the track, down opens the panel.
* ⌃⌘1 to ⌃⌘5 open Home, Tray, Clipboard, Notes and Timer from anywhere.
* The menu bar icon has the same shortcuts, Settings and Quit.

## Requirements

* macOS 14 (Sonoma) or later. That is the deployment target; the app is developed and used on
  macOS 27.
* Xcode 15.3 or later to build (Swift 5.10). It is built and tested here with Xcode 27.
* A MacBook with a notch is the intended home. On a screen without one, Lappet draws a notch-sized
  tab at the top center of the screen instead.
* Developed on Apple Silicon. The build script builds for the Mac it runs on; Intel is untested.

There is no downloadable build. You build it yourself, which also means macOS does not show the
"unidentified developer" warning for it.

## Build and run

| Command | What it does |
| --- | --- |
| `swift build` | Compiles the package. |
| `swift test` | Runs the unit tests. |
| `scripts/build.sh` | Builds `build/Lappet.app`: the app, the Now Playing helper and the icon. |
| `scripts/build.sh --install` | Also copies it to `/Applications` and starts it. |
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

## Permissions

Lappet asks only when a feature needs it. The first launch shows one prompt (location, for the
weather). Everything else waits until you click the feature.

| Permission | Why | When macOS asks |
| --- | --- | --- |
| Location (while in use) | Weather for where you are. The position is rounded to about 10 km before it is used. | At first launch, while weather is on. Not needed if you type a city in Settings or turn weather off. |
| Calendar (full access) | Reading today's events for Home and for the meeting countdown. Lappet never changes events. | When you click Connect Calendar. |
| Reminders (full access) | Keeping your tasks in one Reminders list named Lappet, created when there is none. No other list is read or changed. | When you click the cloud icon on Notes, or Connect in Settings. |
| Camera | The Mirror tile. Nothing is recorded or sent. | The first time you click Mirror. |
| Accessibility | Only for the option "Hide the system overlay": Lappet then handles the volume and brightness keys itself, so only its own indicator shows. | When you turn that option on. Off by default. |

Lappet does not ask for Screen Recording, Full Disk Access, Contacts or Automation.

A few things need no permission but are worth knowing:

* **Clipboard.** While the history is on, Lappet looks at the clipboard about twice a second and
  keeps copied text.
* **Login item.** "Open Lappet at login" in Settings adds it to your login items. It is off until
  you turn it on.
* **Headphone battery.** Read by running the system's own `system_profiler` tool.

## What leaves your Mac

Lappet has no account, no analytics, no crash reporting and no update check. It makes network
requests for one feature only, the weather:

* **Open-Meteo.** While weather is on, Lappet asks `api.open-meteo.com` for a forecast every
  30 minutes, and when you open the panel if the last one is older than 15 minutes. The request
  holds the latitude and longitude rounded to one decimal place (about 10 km), the list of
  forecast fields and units to return, and a User-Agent header that reads
  "Lappet (macOS notch utility)". There is no account, key or identifier. As with any web
  request, the service sees your IP address.
* **Apple's geocoder.** Lappet uses the geocoder built into macOS to turn that rounded position
  into a place name, or the city you typed into a position. Those lookups go to Apple.

Turn weather off in Settings and Lappet makes no network requests at all.

If you connect Reminders, your tasks are stored by the Reminders app, and macOS syncs them like
any other reminder, through whichever account your Reminders use (iCloud for most people).

## Where your data is kept

| What | Where |
| --- | --- |
| Notes, and tasks while Reminders is not connected | `~/Library/Application Support/Lappet/notes.json` |
| Clipboard history | `~/Library/Application Support/Lappet/clipboard.json` |
| Settings, the tray's file list, the last rounded position | macOS preferences under `com.lazarigic.Lappet` |
| Tasks, once Reminders is connected | The Lappet list in Reminders |

These files are plain, unencrypted JSON, readable by anything that runs as you. Keep that in mind
before you leave sensitive text in the clipboard history.

## Now Playing uses a private Apple framework

macOS has no public way for one app to see what another app is playing. Lappet reads it from
MediaRemote, a private framework. Recent macOS versions only answer Apple's own programs there, so
Lappet starts the system's `/usr/bin/perl` with a small library that asks on its behalf (see
[`Helper/`](Helper)). This is unsupported by Apple and can stop working with any macOS update. If
it does, the music card says "Now Playing is unavailable" and the rest of the app keeps working.

The brightness indicator reads the display brightness from another private framework,
DisplayServices, with the same caveat.

For these reasons Lappet could not be distributed through the Mac App Store as it is.

## Scripting

The running app accepts commands, so a script, a shortcut or another tool can drive it:

```bash
/Applications/Lappet.app/Contents/MacOS/Lappet --send open:notes
```

| Command | Effect |
| --- | --- |
| `open` | Opens the panel on Home. |
| `open:home`, `open:tray`, `open:clipboard`, `open:notes`, `open:timer` | Opens that workspace. |
| `close` | Closes the panel. |
| `toggle` | Opens or closes it. |
| `timer:10` | Starts a 10 minute timer. |
| `timer:10:Tea` | The same, named Tea. |
| `connect:calendar`, `connect:reminders` | Starts the matching permission request. |
| `preview:headphones`, `preview:charging` | Shows that live indicator for a few seconds, to see how it looks. |
| `preview:timer` | Starts a real five second timer, so you see the countdown and then the panel that opens with a sound when it ends. |
| `quit` | Quits Lappet. |

Under the hood `--send` posts a distributed notification named `lappet.command` with the command
as its object. Any program running as you on this Mac can send one.

## Demo mode and screenshots

`--demo` (or the environment variable `LAPPET_DEMO=1`) swaps every personal data source for the
sample content in
[`Sources/LappetCore/Demo/DemoData.swift`](Sources/LappetCore/Demo/DemoData.swift). Settings you
change in demo mode go to a throwaway store that is wiped at the next demo launch. A few sample
files for the tray are written to a temporary folder.

`--stage` (or `LAPPET_STAGE=1`) adds a plain backdrop that covers the screen behind the notch, for
clean screenshots. Click the backdrop to quit. `LAPPET_STAGE_COLOR=1E2A44` changes its color.

The images in this README were captured from the real app with:

```bash
scripts/capture.sh
```

That script takes pictures of the screen, so the terminal that runs it needs the Screen Recording
permission. The app itself never asks for it.

## Languages

English, and Serbian (Latin) as a second language. The app follows the language order in System
Settings. To add a language, copy `Resources/sr-Latn.lproj`, rename it and translate the values;
`swift test` checks every language folder and tells you if a string is missing.

## Uninstall

1. Quit Lappet from its menu bar icon.
2. If you turned on "Open Lappet at login", turn it off first, or remove Lappet under System
   Settings, General, Login Items.
3. Delete the app and its data:

   ```bash
   rm -rf /Applications/Lappet.app ~/Applications/Lappet.app
   rm -rf ~/Library/Application\ Support/Lappet
   defaults delete com.lazarigic.Lappet
   defaults delete com.lazarigic.Lappet.demo
   ```

   (`defaults delete` reports an error when there is nothing to delete; that is fine.)

4. If you connected Reminders, your tasks are in the list named Lappet in the Reminders app.
   Delete that list there if you no longer want them, unless it is a list you had before.
5. To clear the permissions you granted: `tccutil reset All com.lazarigic.Lappet`

## Make it your own

The code is a few thousand lines of Swift with no dependencies. The data sources sit behind small
protocols, so you can point a workspace at the tools you use: another calendar, another weather
service, your task manager, a command line tool. [AGENTS.md](AGENTS.md) walks through adding a
workspace, swapping the calendar source, changing the weather provider, adding a live indicator
and connecting a workspace to another tool. It is written for coding agents and reads fine for
people.

If you publish your own version, give it your own name and bundle identifier (`APP_NAME` and
`BUNDLE_ID` in `scripts/build.sh`, `CFBundleIdentifier` in `Resources/Info.plist`, and the demo
store name in `Sources/LappetCore/App/LappetApp.swift`), so its settings and permissions do not
collide with Lappet's.

## License and credits

MIT, see [LICENSE](LICENSE). Made by [Lazar Igić](https://lazarigic.com).

The technique for reading Now Playing through the system perl comes from
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and
contributors. Weather data comes from [Open-Meteo](https://open-meteo.com). Details are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
