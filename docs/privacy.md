# Privacy

Hoverbird has **no accounts, no analytics and no telemetry**. It doesn't phone home, and it has no
server of its own. Everything below runs on your Mac; the few features that talk to the internet say so,
and each one is either essential to what you asked for or switched off until you turn it on.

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
| Copy OTP | A one-time code in a notification | The clipboard of this Mac only (not Universal Clipboard), marked concealed so clipboard histories skip it, and cleared after 90 seconds |
| Focus | — | Daily focus minutes in preferences |
| Cinema · what's playing | Netflix's player controls (title, seek bar) through Accessibility, only while Netflix plays; for other streaming services in a browser or web app, the address of the page that's playing (through Accessibility, once per title) | In memory |
| Cinema · Theater | The streaming site you open in it | Its own website data on this Mac, like a browser's: your sign-ins (kept until you use **Settings › Cinema › Sign out of all**; sign-ins a site would drop when Hoverbird quits are kept for 30 days only if you turn that on in Settings › Cinema), the Netflix profile you use there, and an encryption key for the site's stored data (`Application Support/Hoverbird/Theater/webcrypto.key`, owner-only — never the Keychain) |
| Cinema · Reuse sign-in *(opt-in)* | When you turn on “Reuse my browser sign-in” and grant Full Disk Access: the cookies and local storage of the streaming service's own sites (for Prime Video, also your Amazon sign-in), read from Safari's own data folder — never changed, never any Keychain, and nothing from any other site | In memory, while the Theater is open — never written to the Theater's website data |
| Camera & screen capture | Only while you use them | Your capture folder |
| Diagnostics *(when you export them)* | Menu-bar extras and Notification Center's structure, through Accessibility | `Application Support/Hoverbird/diagnostics.txt` (owner-only), with your name, this Mac's name, your Wi-Fi network and devices, e-mail addresses, phone numbers and long numbers masked, and no notification text |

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
| Accessibility | Notification mirroring, media control fallbacks, window snapping, paste |
| Screen & System Audio Recording | Screenshots, recording, the live video in the artwork, Copy Text |
| Camera / Microphone | The mirror, photos and videos; the microphone only while recording, or while you talk to Hoverbird |
| Calendars & Reminders | Upcoming meetings, reminders next to the calendar |
| Location | Weather and the Wi-Fi network name |
| Bluetooth | Accessory batteries |
| Automation | Controlling Music and Spotify; Cinema's picture modes in Safari and Chrome-family browsers |
| Full Disk Access *(optional)* | Only *Settings › Cinema › Reuse my browser sign-in*, which is off until you turn it on |

You can grant only the ones for features you use; the rest of Hoverbird keeps working.

## Questions

Open a [discussion](https://github.com/prashanth-manchikatla/Hoverbird/discussions), or for anything sensitive follow
[SECURITY.md](../SECURITY.md).
