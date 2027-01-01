<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="Lappet app icon">

# Lappet

A panel around the MacBook notch for music, meetings, files, clipboard, notes, timers and breaks.

<a href="https://github.com/lazarigic/lappet/releases/latest/download/Lappet.zip"><img src="docs/download.svg" width="240" height="64" alt="Download for macOS"></a>

<sub>Free and open source. Apple Silicon and Intel. <a href="#install">How to install</a></sub>

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#requirements)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

![Lappet opening and switching through its workspaces, with sample data](docs/demo.gif)

</div>

Move the pointer to the notch and the panel opens; move away and it folds back. While it is closed,
the notch shows what is going on: the song that is playing, the time left on a timer, a meeting
about to start.

## Install

### In one line

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/lazarigic/lappet/main/install.sh | bash
```

It downloads the latest release, verifies its checksum, puts Lappet in your Applications folder and
opens it. It needs no Xcode and no administrator password, and macOS shows no warning.
[Read the script](install.sh) first if you like. Run the same line again to update.

### By hand

1. [Download Lappet.zip](https://github.com/lazarigic/lappet/releases/latest/download/Lappet.zip),
   unzip it and move Lappet to your Applications folder.
2. Open Lappet. macOS stops it, because the app is not notarized: that needs a paid Apple Developer
   account, which this project does not have. Click Done.
3. Open System Settings, then Privacy & Security, and scroll down to Security. Click Open Anyway
   and confirm with your login password. The button is there for about an hour after you tried to
   open the app.

You do this once per download. [Apple's guide](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac)
describes the same steps. Only do it for apps whose source you trust: the code is here to read, and
[`SHA256SUMS`](https://github.com/lazarigic/lappet/releases/latest) in the release holds the
checksum of the file.

macOS may also hold back the part of Lappet that reads what is playing, because it is a separate
file in the app. If the music card stays empty while music plays, the one-line install avoids that.

### From source

With Xcode 15.3 or later:

```bash
git clone https://github.com/lazarigic/lappet.git
cd lappet
scripts/build.sh --install
```

To look around with made-up sample data first, run `scripts/build.sh` and then
`open build/Lappet.app --args --demo`. More in [docs/building.md](docs/building.md).

### After an update

Lappet has no update check; run the one-line install again when you want the newest version. macOS
ties the permissions you grant to an app's signature. Without a Developer ID that signature changes
with every version, so after an update macOS may ask for Calendar, Reminders, Location or Camera
again. If an old entry in Privacy & Security no longer works, remove it there and allow Lappet
again.

## What it does

### Home

![Home workspace](docs/home.png)

Two rows with the things you look at most. The workspaces are in the bar below the panel.

* **Now playing.** Title, artist, artwork, a progress bar you can drag, and previous, play/pause
  and next. Works with any app that reports to the system's Now Playing (Music, Spotify,
  browsers).
* **Agenda.** The next hours from the Calendar app on a strip, how long until the next meeting, and
  a green button that joins the call when the event has a Google Meet, Zoom, Teams or Webex link.
  On a free day you get the weather for the next hours instead.
* **Tasks.** The first three from Notes. Click the circle to finish one.
* **Weather.** Now, today's high and low, and the chance of rain.
* **The day.** How much is left of it. Set when your day starts and ends in Settings.
* **Apps.** Up to eight apps to open with a click. Add one with the plus, remove one with a right
  click.
* **Switches.** Mute the microphone or the sound for the whole Mac, open the mirror (a live camera
  preview to check how you look before a call), keep the Mac awake, hide Lappet from screen sharing,
  or turn the screen off.
* **Timer.** Drag the ruler to the minutes you need and press play.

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

### Health

![Health workspace with sample numbers](docs/health.png)

Three rings for today: breaks, glasses of water and quiet minutes. Five minutes away from the
keyboard count as a break, or press "Take 5 min" to start one. The circle on the right guides one
minute of slow breathing. After an hour without a break a small reminder shows beside the closed
notch for a minute; it waits while you are in a meeting. Change the hour, or turn the reminder or the
whole workspace off, in Settings. This is a nudge for desk days, not medical advice, and it does not
read Apple Health.

### This Mac

![This Mac workspace with sample numbers](docs/mac.png)

Processor, memory and disk at a glance. If you turn on "Count the time per app", it also shows
which apps were in front today and for how long.

### Claude Code sessions

![Sessions workspace with sample sessions](docs/sessions.png)

If you run several [Claude Code](https://code.claude.com/docs) sessions at once, this shows which
one needs you: waiting for a permission or an answer, finished, working or idle. When a session
starts to wait, or finishes after working for a while, its name appears beside the closed notch.
Click a session to bring forward the app it runs in.

It is off until you turn on "Show Claude Code sessions" in Settings. Lappet then runs the documented
command `claude agents --json` and reads the result. It installs no hook and changes no Claude Code
setting.

### Beside the closed notch

While the panel is closed, small live indicators appear on both sides of the notch: the artwork and
level bars of what is playing, the time left on a timer, volume and brightness when you change
them, headphones when they connect, the charger when you plug it in, and a countdown when a meeting
starts in less than ten minutes, and a reminder to take a break. With Claude Code sessions on, the one that needs you shows here too.
Each can be turned off in Settings.

### Private on calls, awake when needed

* **Hide from screen sharing.** Turn on "Hide Lappet from screen sharing and recordings" in Settings
  and the panel stays visible to you, while macOS is asked to leave it out of video calls, recordings
  and screenshots. Some apps and macOS versions may not respect that, so check before an important
  call. The menu bar icon and the Settings window are not hidden.
* **Keep awake.** The cup button in the panel (Awake on Home, also in the menu bar icon's menu) stops the Mac from
  falling asleep on its own while something long is running. The screen may still turn off and lock,
  and closing the lid still puts the Mac to sleep. It ends when you click it again, quit Lappet, or
  get down to 20% on battery.

### Controls

* Hover over the notch to open it, or click it if you choose "On click" in Settings.
* Two-finger swipe on the closed notch: left or right changes the track, down opens the panel.
* The bar below the panel switches workspaces. ⌃⌘1, ⌃⌘2 and so on open them from anywhere, in the
  order of the bar; point at an icon to see its name and shortcut.
* The menu bar icon has the same shortcuts, Settings and Quit.

## Requirements

* macOS 14 (Sonoma) or later. The app is developed and used on macOS 27.
* A MacBook with a notch is the intended home. On a screen without one, Lappet draws a notch-sized
  tab at the top center of the screen instead.
* Apple Silicon or Intel. It is developed on Apple Silicon; the Intel half is built but not tested.

## Permissions

Lappet asks only when a feature needs it. The first launch shows one prompt (location, for the
weather). Everything else waits until you click the feature.

| Permission | Why | When macOS asks |
| --- | --- | --- |
| Location (while in use) | Weather for where you are. The position is rounded to about 10 km before it is used. | At first launch, while weather is on. Not needed if you type a city in Settings or turn weather off. |
| Calendar (full access) | Reading today's events for Home and for the meeting countdown. Lappet never changes events. | When you click Connect Calendar. |
| Reminders (full access) | Keeping your tasks in one Reminders list named Lappet, created when there is none. No other list is read or changed. | When you click the cloud icon on Notes, or Connect in Settings. |
| Camera | The mirror on Home. Nothing is recorded or sent. | The first time you click Mirror. |
| Accessibility | Only for the option "Hide the system overlay": Lappet then handles the volume and brightness keys itself, so only its own indicator shows. | When you turn that option on. Off by default. |

Lappet does not ask for Screen Recording, Full Disk Access, Contacts or Automation.

A few things need no permission but are worth knowing:

* **Clipboard.** While the history is on, Lappet looks at the clipboard about twice a second and
  keeps copied text.
* **Claude Code sessions.** Only while you have them turned on. Lappet checks every two seconds
  whether files in `~/.claude/sessions` have changed (the dates, not the contents) and then asks
  `claude agents --json` for the list: session names, folders and status. It keeps the list in
  memory only, and it does not read your conversations.
* **Health.** While the workspace is on, Lappet checks four times a minute how long ago the keyboard,
  mouse or trackpad was last used. It does not see what you typed or clicked.
* **Time per app.** Only after you turn it on. Lappet then notes every ten seconds which app is in
  front, never a window title or what you do there. It keeps today only, and turning it off deletes
  the list.
* **Microphone switch.** Lappet sets the microphone's system mute switch; it never listens. The
  microphone stays muted after Lappet quits, until it is turned on again.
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

If you turn on Claude Code sessions, Lappet starts your own `claude` program to read the local list
of sessions, with its telemetry and update check switched off for that call. Lappet sends the list
nowhere.

If you connect Reminders, your tasks are stored by the Reminders app, and macOS syncs them like
any other reminder, through whichever account your Reminders use (iCloud for most people).

## Where your data is kept

| What | Where |
| --- | --- |
| Notes, and tasks while Reminders is not connected | `~/Library/Application Support/Lappet/notes.json` |
| Clipboard history | `~/Library/Application Support/Lappet/clipboard.json` |
| Today's breaks, water and quiet minutes | `~/Library/Application Support/Lappet/wellbeing.json` |
| Today's time per app, while it is on | `~/Library/Application Support/Lappet/app-time.json` |
| Settings, the tray's file list, the apps on Home, the last rounded position | macOS preferences under `com.lazarigic.Lappet` |
| Tasks, once Reminders is connected | The Lappet list in Reminders |

These files are plain, unencrypted JSON, readable by anything that runs as you. Keep that in mind
before you leave sensitive text in the clipboard history.

## Now Playing uses a private Apple framework

macOS has no public way for one app to see what another app is playing, so Lappet reads it from a
private framework, and the display brightness from another. Apple does not support this and any
macOS update can break it; the music card then says "Now Playing is unavailable" and the rest keeps
working. It is also why Lappet is not in the Mac App Store.
[How it works](docs/building.md#now-playing-uses-a-private-apple-framework)

## Scripting

The running app accepts commands, so a script, a Shortcut or another tool can drive it:

```bash
/Applications/Lappet.app/Contents/MacOS/Lappet --send open:notes
```

All commands are in [docs/scripting.md](docs/scripting.md).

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

MIT, see [LICENSE](LICENSE). Made by [Lazar Igić](https://lazarigic.com), who built
it for his own use and shares it as it is. Its sibling is
[Kilter](https://github.com/lazarigic/kilter), a keyboard window arranger.

The technique for reading Now Playing through the system perl comes from
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg and
contributors. Weather data comes from [Open-Meteo](https://open-meteo.com). Details are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
