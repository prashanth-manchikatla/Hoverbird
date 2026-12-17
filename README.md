<div align="center">

<img src="docs/assets/icon.png" width="112" alt="Hoverbird app icon">

# Hoverbird

**The iPhone's Dynamic Island, reimagined for your MacBook's notch. Free and open source.**

[![Build](https://github.com/prashanth-manchikatla/Hoverbird/actions/workflows/ci.yml/badge.svg)](https://github.com/prashanth-manchikatla/Hoverbird/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/prashanth-manchikatla/Hoverbird?include_prereleases&label=release&color=8a63d2)](https://github.com/prashanth-manchikatla/Hoverbird/releases)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111111?logo=apple)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)](https://developer.apple.com/swift/)
[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/prashanth_manchikatla)

[**Download**](#install) · [Features](docs/features.md) · [Build from source](docs/building.md) · [Privacy](docs/privacy.md) · [Discussions](https://github.com/prashanth-manchikatla/Hoverbird/discussions)

<img src="docs/assets/banner.svg" alt="Hoverbird — the Dynamic Island for your Mac" width="100%">

</div>

---

Hoverbird turns the notch on your MacBook into a living, iPhone-style **Dynamic Island**. Hover it to open a
glass panel with your media, timers, notes, AI usage and more; while you work, it shows live activities
around the camera — a recording, a timer, an AI agent that needs your permission — the way an iPhone does.

It is built to disappear when you don't need it: every feature is **event-driven**, so it idles at
**~0 % CPU** with a small memory footprint, and **nothing leaves your Mac** unless you turn on a feature that
says so.

## Highlights

<table>
<tr>
<td width="50%" valign="top">

### 🎬 YouTube, right in the notch
Play a video on YouTube — in any browser or as a web app — or in a player like IINA, VLC or QuickTime, and the island shows **the video itself**, live, with its title and controls. YouTube's controls work in the background and from other desktops; copy-protected streams (Netflix, Prime Video…) show their artwork and episode instead.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/youtube.gif" alt="A YouTube video playing inside the island">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/cinema-theater-modes.png" alt="The Theater on the whole 1.54:1 screen: a 16:9 film in Fit, Fill, Smart and Stretch">

</td>
<td width="50%" valign="top">

### 🎞️ Cinema: the whole screen, your way
Netflix, Prime Video, JioHotstar and other streaming sites can play in the **Theater**, Hoverbird's own full screen. It uses the *whole* 1.54:1 display, the strip beside the notch included; macOS keeps every full-screen app in a 16:10 area below it. Choose how a 16:9 film fills it: **Fit**, **Fill**, **Smart** (the default) or **Stretch**, plus Zoom, from the island or with the **A** key. When a show or film starts in a streaming app, web app or browser tab, the island offers once to **move it into the Theater**, at the same second. It can reuse your browser's sign-in, so there's no extra login or device.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 📺 A mini player that stays put
Switch to another app or swipe to another Space and the film keeps playing in a **floating mini player**, fixed to your screen like Picture in Picture. Drag it anywhere; let it go more than halfway past an edge and it tucks away. **Resize it from any edge or corner** and the picture still fills it. Play/pause, ±10 s, mute and the time appear on hover; click it to go back to full screen.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/cinema-mini-player.png" alt="The mini player floating over an editor, with play/pause, ±10 s, mute and the time">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/ai-usage.png" alt="AI Usage tab in the island: Claude's limits, sessions by name at work, today's and this week's tokens">

</td>
<td width="50%" valign="top">

### ✦ AI usage, live
**Claude Code**, **Codex**, **Gemini CLI** and **Grok CLI** usage at a glance: the 5-hour and weekly limits with a pace marker, tokens per prompt, running agents and what they're doing, and alerts before you hit a limit. **Every session by name**: tap one for its prompts, calls, tools, files, tokens and cost. API accounts (OpenRouter, OpenAI, DeepSeek) too.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 🪟 Window snapping
Snap the front window into halves, thirds, quarters and more — from the island or with ⌃⌥ shortcuts. **Arrange** splits the screen between the windows you pick (2–6), in the order you click them — swap zones by dragging or clicking two; **Apps** quits apps in one place.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/windows.png" alt="Window snapping layouts">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/notifications.png" alt="Notifications in the island, with ✨ Ask AI">

</td>
<td width="50%" valign="top">

### 🔔 Notifications, iPhone included
Notification banners — including your iPhone's — land in the island. Read them in full, copy a one-time code with one tap, open or clear them; order and ride updates become a live activity with an ETA. Hoverbird keeps Slack (and other chat apps you pick) running hidden, so their messages arrive even with the app closed.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 📷 Camera
A mirror on every tab. Take a photo, record a video with sound, or go full screen. It always starts with your Mac's camera, with a one-click switch to a nearby iPhone (Continuity Camera).

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/camera.png" alt="Camera mirror next to a playing video">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/monitor.png" alt="System monitor in the island">

</td>
<td width="50%" valign="top">

### 📈 System monitor
CPU per cluster with frequency and temperature, GPU, memory pressure, power and I/O — live, with no admin rights. A detailed window adds per-core graphs, every sensor and a process table.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 🍅 Focus, timers & stopwatches
Pomodoro focus sessions with breaks, streaks and generated focus sounds. Run any number of timers and stopwatches side by side — the closed island keeps counting.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/focus.png" alt="Timers, stopwatches and a Focus session">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/notes.png" alt="Notes and to-dos in the island">

</td>
<td width="50%" valign="top">

### ☑︎ Notes & to-dos
A to-do list and a quick note, one hover away. Tick things off right in the island; a small glass panel opens for typing without stealing focus from your app.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 📸 Capture & screen tools
Screenshots and screen recordings, plus **Copy Text** from anything on screen (on-device OCR), **Scan QR** and **Pick Color**.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/capture.png" alt="Capture tab: screenshots, recordings, Copy Text, Scan QR, Pick Color and Ask about Screen">

</td>
</tr>
<tr>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/clipboard.png" alt="Clipboard history in the island, with the note that shows when Links are full">

</td>
<td width="50%" valign="top">

### 📋 Clipboard history
Text, links, colours, images and files you copied, with pins and filters. **You choose how many of each kind to keep** (50 texts, 30 links, 20 images, 20 files to start). Once a kind is full, each new copy replaces its oldest, and a tiny note at the bottom turns yellow as it fills and orange when it's full. Pinned items never go. Copied links lose their tracking junk, and ⌃⌥V pastes as plain text.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### 🫧 Make the island yours
**Settings › Island › Glass** starts from eight looks (Solid black, Black glass, Smoked, Frosted, Tinted window, Liquid Glass, Liquid Clear — the default — and Midnight). Then tune opacity, frost, tint, edge highlight, gloss, shadow and what sits under the notch, with a live preview over a web page, code or wallpaper that stays pinned at the top while you scroll. **Settings › Top bar** turns each tab and button on or off. Nothing changes until you press **Apply**, and **Default** brings back Hoverbird's own look.

</td>
<td width="50%" valign="top">

<img src="docs/assets/screenshots/settings-glass.png" alt="Settings › Island › Glass: a live preview and eight looks to start from">

</td>
</tr>
<tr>
<td width="50%" valign="top">

### ✨ Ask about anything you copy or see
Tap ✨ on a Clipboard card, pick an area of the screen (⌃⌥S), or hold ⌃⌥T and just say it: **Smart Actions** summarize, explain, translate, rewrite or pull out the to-dos and dates — or do what you type or say. It runs on your Mac with Apple's on-device model and speech recognition: free, offline, and nothing leaves the Mac. Hoverbird listens with the Mac's own microphone, so your earbuds keep playing music. Needs macOS 26 with Apple Intelligence.

</td>
<td width="50%" valign="top">

### 🔔 Ask your notifications
**✨ Ask AI** at the top of the Notifications tab: *summarize everything*, *what should I look at first*, *read the important ones one by one*, *explain this*, *mark everything from Alex as read*, *clear all*. Say it or type it and it happens at once — with Undo for marking, and a confirm before deleting more than one.

</td>
</tr>
</table>

<p align="center"><sub>Video in the YouTube demo: <i>Big Buck Bunny</i> © Blender Foundation, <a href="https://creativecommons.org/licenses/by/3.0/">CC BY 3.0</a>. Notifications and clipboard show demo content; the Cinema pictures use a test film made for them.</sub></p>

**And more:** 💬 Ask Hoverbird (hold Right Option and say what you want, or type it at the bottom of Home: open, quit and switch apps, split screen, take a selfie…) · ☕️ Awake (keep the Mac up, even with the lid closed — or on every time Hoverbird starts) · 📅 meeting alerts with a Join button, a calendar and weather · 🔊 volume and brightness in the notch · 🎧 AirPods and accessory batteries · 🗂 Shelf with AirDrop · ⚡️ your Shortcuts · ⬇️ download and drive alerts · 🎙 one-key microphone mute · 🔒 lock in one click.

<p align="center">
  <img src="docs/assets/screenshots/ai-window.png" alt="The AI Usage window: limits, charts and every session by name" width="88%">
  <br><sub>The AI Usage window: limits with pace, 30-day history, and tables for tasks, sessions, models, projects and every call — all exportable to CSV.</sub>
</p>

## Everything it does

| | |
|---|---|
| **Live Activities** | Recording, timers, iPhone orders & rides, iPhone Live Activities, next meeting and meeting alerts, media, Awake — one primary activity wraps the camera, a second floats as a bubble, iPhone-style. |
| **Island** | Hovering opens the section for what you did last (a copy → Clipboard, a video → Home, an agent at work → AI Usage, a screenshot → Capture, a download → Shelf); volume, display and keyboard brightness shown in the notch instead of macOS's indicator (or keep Apple's, *Settings › HUDs*). |
| **Media** | Now Playing for every app (Music, Spotify, browsers, web apps), lyrics, visualizer — and the playing **video itself** in the artwork. |
| **Cinema** | Streaming sites on the whole 1.54:1 screen (the Theater) with Fit, Fill, Smart and Stretch plus Zoom; an offer to move a show or film into the Theater when it starts, at the same second; posters for every service; a floating mini player you can drag, tuck and resize, which stays put when you swipe between Spaces; a quiet island and held notifications while you watch, and what you missed afterwards. |
| **Look** | Eight glass looks to start from, then opacity, frost, tint, edge highlight, gloss and shadow with a live preview; a Top bar page that turns each tab and button on or off. |
| **AI Usage** | Limits, tokens, tasks, running agents and alerts for Claude Code, Codex, Gemini CLI, Grok CLI and API accounts; every session by name, with its prompts, calls, tools, files, tokens and cost. |
| **Focus** | Pomodoro sessions, focus sounds, streaks, 20-20-20 eye-break reminders. |
| **Notes** | To-dos and a quick note, saved only on your Mac. |
| **Camera** | A mirror on every tab; photos, video with sound, full screen. Uses your Mac's camera, with a one-click switch to a nearby iPhone (Continuity Camera). |
| **Capture** | Screenshots, screen recording (system audio + mic), Copy Text (OCR), Scan QR, Pick Color. |
| **Clipboard** | History of text, links, colours, images and files; a limit for each kind that works like a ring (the newest copy replaces the oldest), with a small yellow/orange note as it fills; pinning; tracking stripped from copied links; paste as plain text. |
| **Notifications** | Mirrors notification banners (including your iPhone's), with read, copy OTP, open, mark read and clear; keeps Slack and other chat apps you pick running hidden so their messages arrive; **✨ Ask AI** summarizes, ranks, reads one by one, explains, marks or clears them by voice or typing. |
| **AI & Voice** | Apple's on-device model and speech recognition (macOS 26 with Apple Intelligence; free, offline, nothing leaves the Mac). Smart Actions on copied text, images and screen areas: summarize, explain, translate, rewrite, to-dos & dates, or your own instruction, by voice or typing. Listens with the Mac's own microphone, so Bluetooth earbuds stay out of call mode. |
| **Ask Hoverbird** | Hold Right Option and say what you want, or type it in the Ask field at the bottom of Home, right in the island: open any section or settings page, start timers, keep notes and to-dos, turn Awake on, take screenshots and recordings, arrange windows, open, quit and switch to any app, split the screen with any app, go to the next full-screen app, take a photo or a short video with the camera, control the mic and music, hear what you missed, your latest email or messages, or how your Mac is doing — several at once. If it can't do something yet, **Report** sends just that request and Hoverbird's version to the developer, only when you click it. Anything else is answered on the Mac by Apple's on-device model; questions of fact can go to Apple Intelligence's cloud model (Private Cloud Compute) once you add its shortcut with one click. |
| **Meetings** | An alert before a meeting and when it starts, with one-click Join (Zoom, Meet, Teams, Webex, FaceTime); mute the microphone for every app at once (⌃⌥M), a "Muted" indicator during calls, camera-in-use alerts. |
| **Windows** | Snap layouts (halves, thirds, quarters…), split the screen between the windows you pick (2–6, in your order), quit apps. |
| **Devices** | AirPods and Bluetooth batteries, charging, connectivity, battery alerts at your levels, downloads and drives. |
| **Monitor** | CPU (per cluster), GPU, memory, power and temperatures — no admin rights needed. |
| **Awake** | Keep the Mac awake for a while, until a time, or with the lid closed — or turn it on by default, so it's on every time Hoverbird starts, updates included. |

See **[docs/features.md](docs/features.md)** for the complete tour.

## Install

### One command

Paste this into Terminal. It downloads the latest release, checks it, puts Hoverbird in **Applications**
and opens it — nothing to drag, and macOS doesn't stop the first launch:

```bash
curl -fsSL https://github.com/prashanth-manchikatla/Hoverbird/releases/latest/download/install.sh | bash
```

The [installer](Scripts/install.sh) checks the download against the checksum the release lists and checks
that the app is signed with Hoverbird's release key before it changes anything. Run the same command to
reinstall from scratch. `HOVERBIRD_VERSION=1.2.3` installs a particular release.

> [!IMPORTANT]
> **Built Hoverbird yourself?** Don't replace your build with the release: macOS ties Hoverbird's
> permissions to the key a copy is signed with, so features that need them (the Netflix poster, the live
> video, the camera…) stop working until you grant every permission again. The installer asks before it
> does that. Keep your build up to date with *Update Now* or `./Scripts/build.sh --install`. (Maintainers
> with the release key can sign their builds with it — then both are the same app:
> [docs/building.md](docs/building.md#stable-signing-recommended-for-development).)

### Disk image

1. Download **Hoverbird-*version*.dmg** from the [latest release](https://github.com/prashanth-manchikatla/Hoverbird/releases/latest).
2. Open it and drag **Hoverbird** onto **Applications**.
3. Open Hoverbird. The first time, macOS says it can't check the developer — Hoverbird isn't notarized by
   Apple yet — so go to **System Settings › Privacy & Security** and click **Open Anyway** (only once).

The first launch shows one **Allow Hoverbird** screen with every permission and what it's for: **Allow All**
asks for each in turn, or allow only the ones you want ([Permissions](#permissions)). Hoverbird starts at
login from then on.

### Updates

Hoverbird updates itself. Once a day it asks GitHub whether there's a newer release (a check that can't get
through — no network yet after waking, say — is tried again within minutes); when there is, the
island says **"Hoverbird 1.2.0 is available"** — *What's New* opens *Settings › About › Updates*, which shows
what's new (every release since yours) with **Update Now** right below it (*Check for New Releases* there
looks any time). Update Now downloads it, checks it, swaps it in and restarts Hoverbird, in under a minute. Your settings and
permissions stay as they are: every release is signed with the same Hoverbird release key, so macOS
recognises the new version as the same app. *Later* reminds you again in three days, *Skip This Version*
doesn't; the menu bar menu and *Settings › About › Updates* have the update too, and the daily check can
be turned off there. Nothing is downloaded or installed until you click Update Now. If *Settings › Awake ›
Turn Awake on by default* is on, Awake is back on as soon as the new version starts.

If you [built Hoverbird yourself](#build-from-source), Update Now builds the new release from source
instead, so it stays signed with your own identity — see [docs/building.md](docs/building.md#updating-a-build-of-your-own).

#### Verify a download

Hoverbird isn't signed with an Apple Developer ID yet, so macOS can't vouch for it — but you can check
that a file is exactly what this repository's release workflow built from the tagged commit, and that the
app is signed with Hoverbird's release key (`.github/release_certificates`):

```bash
shasum -a 256 -c Hoverbird-<version>.dmg.sha256         # the file isn't damaged
gh attestation verify Hoverbird-<version>.dmg -R prashanth-manchikatla/Hoverbird   # GitHub built it, from this repo
codesign -dr- /Applications/Hoverbird.app               # certificate root = H"824cc8dc…" — the release key
```

The release notes repeat the checksums, and releases can't be changed after they're published. Each
release also lists what's inside it (`Hoverbird-<version>.spdx.json`, a software bill of materials).

### Build from source

Only Apple's Command Line Tools are needed — no Xcode, no package manager:

```bash
git clone https://github.com/prashanth-manchikatla/Hoverbird.git
cd Hoverbird
./Scripts/build.sh --install   # builds, installs to /Applications and launches
```

Details, options and troubleshooting: **[docs/building.md](docs/building.md)**.

### Requirements

- macOS 14 Sonoma or later (macOS 26 Tahoe recommended; Liquid Glass and some extras need it)
- A Mac with Apple silicon. Designed for MacBooks with a notch; it also works on displays without one.

## Permissions

Hoverbird asks only for what a feature needs, and every feature works on its own. The first launch lists
them all on one screen with **Allow All**, and *Settings › Permissions* shows the same checklist any time.
macOS still shows its own Allow for each one: no app can grant itself a permission.

If macOS ever switches one off again — after an update or a reinstall signed differently, a reset in
System Settings — Hoverbird says so in the island with **Fix**, instead of the feature quietly stopping.

| Permission | Used for |
|---|---|
| Accessibility | Notification mirroring, iPhone Live Activities, the Netflix poster, media fallbacks, window snapping, the volume and brightness keys, ⌘C ⌘C, paste, Ask Hoverbird's Right Option key and its split screen |
| Screen & System Audio Recording | Screenshots, screen recording, the live video in the artwork, Copy Text |
| Camera / Microphone | The mirror, photos and videos (also when you ask Hoverbird for one), sound in screen recordings; the mic is on only while recording, or while you talk to Hoverbird (no Speech Recognition permission needed) |
| Calendars & Reminders | Upcoming meetings, meeting alerts and the Join button, reminders next to the calendar |
| Location | Weather, and the Wi-Fi network name |
| Bluetooth | AirPods and accessory batteries |
| Downloads folder | Finished-download alerts and the Shelf |
| Desktop folder | Saving screenshots and recordings there (the default folder) |
| Automation | Controlling Music and Spotify; Cinema's picture modes in Safari and Chrome-family browsers |
| Full Disk Access *(optional)* | Only for *Settings › Cinema › Reuse my browser sign-in* (off unless you turn it on) |

**Optional:** *AI Usage › Show live limits* reads the sign-in Claude Code already keeps in your Keychain,
only after you turn it on. Read **[docs/privacy.md](docs/privacy.md)** for exactly what each feature touches,
and **[docs/security.md](docs/security.md)** for how Hoverbird keeps those permissions to itself.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘⇧I | Open or close the island |
| ⌘⇧H | Peek at what's playing |
| ⌃⌥C · ⌘C ⌘C | Open the clipboard |
| ⌃⌥L | Open Notifications |
| ⇧⌘2 | Copy text from the screen |
| ⌃⌥S | Ask about Screen: pick an area, then summarize, explain, translate… |
| Hold ⌃⌥T | Say what to do with what you copied last |
| Hold Right Option | Ask Hoverbird: say what you want and let go (press it twice to keep listening) |
| Tap Right Option | Type in the Ask field at the bottom of Home |
| ⌃⌥M | Mute / unmute the microphone in every app |
| ⌃⌥V | Paste as plain text |
| ⌃⌥A | Turn Awake on or off |
| ⌃⌥ ← → ↑ ↓ · ↩ · ⌫ | Snap the front window to a half · fill · restore |
| ⌃⌥ D / F / G | Snap to the left / center / right third |

You can change every shortcut except the window-snapping ones in Settings, and give a key to more there:
screenshot a selection or the full screen, record a selection, start or stop a full-screen recording,
and pick a colour from the screen. Right Option can't be changed, but each of its two uses has a switch in
*Settings › AI & Voice*.

- **In the Theater:** **A** switches the picture mode (Fit → Fill → Smart → Stretch) · **Esc** drops to the
  mini player (twice closes the Theater) · **⌘W** closes · **⌘[** / **⌘]** go back / forward · **⌘R** reloads.
- **In the camera's full screen:** **Space** takes a photo · **R** starts or stops a video · **Esc** closes.

## FAQ

<details>
<summary><b>Does it slow my Mac down?</b></summary>

No. Hoverbird reacts to system events instead of polling — file-system events, power, audio and
network notifications — so it idles near 0 % CPU. Heavier work (live video, the system monitor) only runs
while that view is open.
</details>

<details>
<summary><b>How does AI Usage know my limits without an API key?</b></summary>

Claude Code, Codex, Gemini CLI and Grok CLI already write detailed logs on your Mac; Hoverbird reads
them locally. For the exact percentages Claude Code shows in `/usage`, you can opt in to *Show live
limits*, which uses Claude Code's own sign-in. See [docs/privacy.md](docs/privacy.md).
</details>

<details>
<summary><b>Can it track ChatGPT or Grok chats in the browser?</b></summary>

Chat apps don't record token usage on your Mac, so there is nothing to read. Hoverbird tracks the
**Codex** limits of your ChatGPT plan, **Grok CLI** and SuperGrok credits, and API accounts.
</details>

<details>
<summary><b>Will it work without a notch?</b></summary>

Yes — on external displays and Macs without a notch the island floats at the top center of the screen.
</details>

## Roadmap

Next up: answering an agent's permission prompts from the island, file actions
on the Shelf (convert, compress, remove background, merge PDFs), a teleprompter, and a world clock. Ideas
are welcome in [Discussions](https://github.com/prashanth-manchikatla/Hoverbird/discussions/categories/ideas).

## Contributing

Bug reports, ideas and pull requests are all welcome. Start with **[CONTRIBUTING.md](CONTRIBUTING.md)** —
it covers the build, the project layout and the few principles that keep Hoverbird fast. Please follow
the [Code of Conduct](CODE_OF_CONDUCT.md), and report security issues privately as described in
[SECURITY.md](SECURITY.md).

## Support Hoverbird

Hoverbird is free, and it stays free. If it has become part of your day and you'd like to say thanks, you can
**[buy me a coffee](https://buymeacoffee.com/prashanth_manchikatla)** ☕ — it helps me keep building it.
Starring the repo, telling a friend and reporting bugs help just as much.

## Credits

Hoverbird is built on **[boring.notch](https://github.com/TheBoredTeam/boring.notch)** by TheBoredTeam
and its contributors, whose work made this project possible. It also uses
[Defaults](https://github.com/sindresorhus/Defaults),
[KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts),
[LaunchAtLogin](https://github.com/sindresorhus/LaunchAtLogin-Modern),
[SwiftUI-Introspect](https://github.com/siteline/swiftui-introspect),
[SkyLightWindow](https://github.com/Lakr233/SkyLightWindow),
[MacroVisionKit](https://github.com/TheBoredTeam/MacroVisionKit),
[mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), and code adapted from
[NotchDrop](https://github.com/Lakr233/NotchDrop), [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit),
[Calendr](https://github.com/pakerwreah/Calendr) and [Parrot](https://github.com/avaidyam/Parrot). See [NOTICE](NOTICE) and
[THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).

Hoverbird is an independent project and is not affiliated with Apple, Anthropic, OpenAI, Google or xAI.

## License

Hoverbird is free software, licensed under the **[GNU General Public License v3.0](LICENSE)**.
