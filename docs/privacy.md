# Privacy

Hoverbird has **no accounts, no analytics and no telemetry**. It doesn't phone home. Everything below runs on
your Mac; the few features that talk to the internet say so, and each one is either essential to what you asked
for or switched off until you turn it on. The only thing that ever goes to Hoverbird's developer is a
**Report** you click yourself (see *Ask Hoverbird's Report* below).

## What stays on your Mac

| Feature | What it reads | Where results are kept |
|---|---|---|
| AI Usage | Logs your AI tools already write: `~/.claude`, `~/.codex`, `~/.gemini`, `~/.grok`; the names of running Claude Code sessions (`~/.claude/sessions`); when you open one session in the island, that session's Claude Code log, for its tools, files, commands and pages | In memory only (one session's details are dropped when you close it). Prompt text is shown in the app but never written anywhere by Hoverbird |
| Which section the island opens to | What you did last: a new clipboard item, media starting, an AI agent starting work, the app you switch to (its bundle id), a screenshot or download, the tab you pick | In memory only: the last few actions and when, never what you copied |
| Notes | — | `~/Library/Application Support/Hoverbird/notes.json` (owner-only) |
| Clipboard history | The clipboard (skipping password managers, concealed items and the one-time codes Hoverbird copies) | `Application Support/Hoverbird/clipboard.json` and its images (owner-only) |
| Notifications | Notification banners, through Accessibility | In memory |
| Copy Text / Scan QR | The area of the screen you select, read with Apple's on-device Vision | The clipboard |
| Smart Actions | Only the text you pick: a clipboard item, the text in a clipboard image, or the text in a screen area you select (read with Apple's on-device Vision) | Sent only to Apple's on-device model and translator on this Mac, never to a server. The result stays in memory until you copy it, paste it or save it to Notes, and is dropped when you close it |
| AI in Notifications | The notifications Hoverbird already mirrors (above), only when you ask the ✨ to summarize, explain or answer a question about them | Sent only to Apple's on-device model on this Mac, never to a server. The answer stays in memory and is dropped when you close it. Showing, ranking, marking and deleting don't use the model |
| Talking to Hoverbird | Your voice, only while you hold the talk shortcut or press **Say** / **Try voice** | Turned into text on this Mac by Apple's on-device recognizer. Audio is never written anywhere; the words stay in memory. macOS shows its orange microphone dot while Hoverbird listens |
| Ask Hoverbird | What you type or say to it (your voice as in *Talking to Hoverbird*). To answer: the notifications Hoverbird already mirrors; this Mac's CPU, memory and temperature, and the busiest apps, only when you ask; your open windows, only when you ask to arrange them; which of Hoverbird's switches and shortcuts are on; and, for Apple's on-device model, a short “right now” note: the time, what's playing, your timers, Coffee, the battery, the weather Hoverbird already shows, your next event's title and time, the number of unread notifications and the app in front. When you ask to open, quit, switch to or split apps: the names of the apps in your Applications folders and of the apps running, and Mission Control's list of Spaces (which apps are in full screen) | Understood on this Mac: Hoverbird's own rules first, then Apple's on-device model, which also writes chat answers. Only questions of fact, and only once you've set up Apple's cloud model, go to Apple (see below). The last three questions and answers stay in memory for five minutes, so follow-ups make sense. Requests Hoverbird couldn't do are kept in a log (next row) |
| Ask Hoverbird · can't-do log | Only requests Hoverbird couldn't do: the words as you said or typed them, whether you said or typed them, what Hoverbird made of them and why it couldn't, the time, and Hoverbird's and macOS's versions. Never notification text, the clipboard or anything on the screen | `Application Support/Hoverbird/ask-cant-do.json` (owner-only), the last 200. Clear it in *Settings › AI & Voice › What Hoverbird can't do yet* |
| Ask Hoverbird · camera | The camera (and, for a video, the microphone), only for the photo or video you asked for, while its mirror shows in the island | Your capture folder |
| Copy OTP | A one-time code in a notification | The clipboard of this Mac only (not Universal Clipboard), marked concealed so clipboard histories skip it, and cleared after 90 seconds |
| Focus | — | Daily focus minutes in preferences |
| Cinema · what's playing | Netflix's player controls (title, seek bar) through Accessibility, only while Netflix plays; for other streaming services in a browser or web app, the address of the page that's playing (through Accessibility, once per title) | In memory |
| Cinema · Theater | The streaming site you open in it; while it plays, the episode and the second you've reached | The episode and second stay in memory and go only to the app or Safari tab you came from, when you leave (for Netflix, by opening that episode's own `www.netflix.com/watch/…` address in it). Its own website data on this Mac, like a browser's: your sign-ins (kept until you use **Settings › Cinema › Sign out of all**; sign-ins a site would drop when Hoverbird quits are kept for 30 days only if you turn that on in Settings › Cinema), the Netflix profile you use there, and an encryption key for the site's stored data (`Application Support/Hoverbird/Theater/webcrypto.key`, owner-only — never the Keychain) |
| Cinema · Reuse sign-in *(opt-in)* | When you turn on “Reuse my browser sign-in” and grant Full Disk Access: the cookies and local storage of the streaming service's own sites (for Prime Video, also your Amazon sign-in), read from Safari's own data folder — never changed, never any Keychain, and nothing from any other site | In memory, while the Theater is open — never written to the Theater's website data |
| Camera & screen capture | Only while you use them | Your capture folder |
| Diagnostics *(when you export them)* | Menu-bar extras and Notification Center's structure, through Accessibility | `Application Support/Hoverbird/diagnostics.txt` (owner-only), with your name, this Mac's name, your Wi-Fi network and devices, e-mail addresses, phone numbers and long numbers masked, and no notification text |

**Ask Hoverbird and Apple's cloud model:** if you set it up (“set up Apple's cloud model”, or *Settings › AI &
Voice › Apple's cloud model*), a
question the on-device model sees as a question of fact (“who wrote Hamlet?”) goes to Apple Intelligence's larger
model on Apple's Private Cloud Compute, through the “Hoverbird Ask” shortcut Hoverbird made and you added. Sent:
the question, earlier questions and answers of that same kind from the last five minutes, and today's date. Never
sent: the “right now” note, notifications, email, messages, music, your calendar, answers that came from this Mac,
or anything else on it. Apple's Private Cloud Compute processes the request and doesn't keep it (Apple's own
promise for Apple Intelligence). On the way, the question and the answer are in two small files that only you can
read, deleted as soon as the answer is back. Hoverbird's own actions and chat never leave your Mac. Switch it off
with *Send questions of fact to Apple's cloud model*, or delete the shortcut in Shortcuts.

**Ask Hoverbird's Report:** when Hoverbird can't do something you asked, the island says so and offers **Report**,
with a line saying what it sends. Nothing is sent unless you click it (or say “report that”). Sent: that one
request (the words you used, up to 500 characters), whether you said or typed it, what Hoverbird made of it and
why it couldn't, the time, and Hoverbird's and macOS's versions. Never sent: your name, email, Apple account or
any identifier of you or your Mac, other requests, notifications, the clipboard, or anything on your screen. It
goes to a small Google Apps Script web app run by Hoverbird's developer, which emails it to the developer, so a
later version can do it. Builds made without that web app's address (for example your own, unless you set one up
as in [Scripts/report-relay](../Scripts/report-relay/README.md)) don't show Report at all, and releases don't show it
until the developer's web app is live.

**Ask Hoverbird's key:** to notice Right Option, Hoverbird watches only the modifier keys (⇧ ⌃ ⌥ ⌘) going down
and up, never which other keys you press. While you hold Right Option it reads only the system's running count of
key presses and clicks, to tell ⌥-letter typing from a tap, and while an answer is in the island it looks at key
presses for Esc alone. Nothing about your typing is kept.

**Privacy mode** for screen sharing: the eye button in the island's AI tab, or *Settings › AI Usage › Hide
prompts, commands and project names* (also hides file and session names; the numbers stay).
Hoverbird can also hide all its windows from screenshots and screen sharing (*Settings › Island*). With
*Show on lock screen* on, the island shows only what's playing, timers and charging while your Mac is locked.

Hoverbird's folders are readable only by you. Other apps you run can still read your files, as with any
app that isn't sandboxed — see [docs/security.md](security.md).

## What uses the network

| Feature | Talks to | When |
|---|---|---|
| Weather | Open-Meteo (`api.open-meteo.com`), and Apple's geocoder for your city's name | When the Calendar section shows weather |
| Lyrics | LRCLIB (`lrclib.net`) | When lyrics are shown for a song — never for movies and shows |
| Cinema · Netflix picture | The title's public page on `www.netflix.com` (only its first few KB) and its image on Netflix's image servers (`*.nflxso.net`) — no cookies, nothing about you | Once per title, while it plays on Netflix |
| Cinema · streaming picture | The public page you're watching on another streaming service in a browser or web app (only its first ~96 KB, from that service's own site) and the picture it names (`og:image`) — no cookies, nothing about you | Once per title, while it plays there |
| AI Usage · live limits *(opt-in)* | `api.anthropic.com` (Claude), `chatgpt.com` (Codex), `cli-chat-proxy.grok.com` (Grok) | Every few minutes while it matters; only for providers you switched on |
| AI Usage · API accounts *(opt-in)* | `openrouter.ai`, `api.openai.com`, `api.deepseek.com` | Every 10 minutes, only for keys you added |
| Update check | `api.github.com` (this repository's releases; for a build made from source, a compare of its commit with the newest release) — no cookies; the User-Agent says only the version | Once a day (a check that failed: again after 10 minutes, then less often — at most every two hours); turn it off in *Settings › About › Updates* |
| Update Now | `github.com` — that release's zip and checksum (GitHub serves the files from `*.githubusercontent.com`), or for a build of your own, its source with git | Only when you click Update Now |
| Ask Hoverbird · Report | `script.google.com` (the developer's Apps Script web app; Google answers from `script.googleusercontent.com`) — no cookies; only the one request and versions above | Only when you click Report (or say “report that”) |

### Live limits and sign-ins

Live limits read the sign-in the provider's own CLI already keeps on your Mac — Claude Code's in the
Keychain (`Claude Code-credentials`), Codex's in `~/.codex/auth.json`, Grok CLI's in
`~/.grok/auth.json`. Hoverbird:

- reads it only while you have live limits turned on — once per launch, and again when it expires;
- reads Claude Code's the same way Claude Code does, through Apple's `security` tool, so macOS
  doesn't show a password prompt;
- sends that token **only** to its own provider, to read your usage;
- never writes it to disk, logs it, or shows it;
- never refreshes it (refreshing would rotate the CLI's sign-in and log it out).

The Claude plan name (Pro, Max 5×, Max 20×…) comes from the account profile Claude Code keeps in
`~/.claude.json`, because the sign-in still says the plan you had when you logged in. Hoverbird reads
only the plan fields from that file.

API keys you add in Settings are stored in the macOS Keychain and sent only to their provider.

## Permissions

| Permission | Why |
|---|---|
| Accessibility | Notification mirroring, media control fallbacks, window snapping, paste, Ask Hoverbird's Right Option key, and its split screen and full-screen switching |
| Screen & System Audio Recording | Screenshots, recording, the live video in the artwork, Copy Text |
| Camera / Microphone | The mirror, photos and videos (also when you ask Hoverbird for one); the microphone only while recording, or while you talk to Hoverbird |
| Calendars & Reminders | Upcoming meetings, reminders next to the calendar |
| Location | Weather and the Wi-Fi network name |
| Bluetooth | Accessory batteries |
| Automation | Controlling Music and Spotify; Cinema's picture modes in Safari and Chrome-family browsers |
| Full Disk Access *(optional)* | Only *Settings › Cinema › Reuse my browser sign-in*, which is off until you turn it on |

You can grant only the ones for features you use; the rest of Hoverbird keeps working.

## Questions

Open a [discussion](https://github.com/prashanth-manchikatla/Hoverbird/discussions), or for anything sensitive follow
[SECURITY.md](../SECURITY.md).
