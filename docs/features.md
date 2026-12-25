# Feature tour

Everything Hoverbird does, area by area. Most features have a page in **Settings** where they can be
tuned or switched off.

- [The island](#the-island) · [Live Activities](#live-activities) · [Media](#media) · [AI Usage](#ai-usage)
- [Focus, timers & stopwatches](#focus-timers--stopwatches) · [Notes](#notes) · [Camera](#camera)
- [Capture & screen tools](#capture--screen-tools) · [Clipboard](#clipboard) · [Notifications & iPhone](#notifications--iphone)
- [Meetings, microphone & camera](#meetings-microphone--camera) · [Windows](#windows) · [Devices & files](#devices--files)
- [Monitor](#monitor) · [Awake](#awake) · [Calendar & weather](#calendar--weather)

---

## Look

- **Midnight Glass:** Hoverbird's icon is a glass hummingbird hovering at the island, glowing on deep midnight
  blue, drawn on the macOS icon shape. The menu bar shows the same hummingbird, tinted for light and dark menu
  bars. Buttons and switches follow the accent colour in System Settings, like Apple's own apps.
- The icon's source is `Resources/Icon/AppIcon.svg`; `Scripts/make_icons.sh` builds `Resources/AppIcon.icns`.
- **A bird all the way through:** the island opens like a bird spreading its wings (see below), the hummingbird
  keeps empty sections company (it hovers for a moment, then rests), a small flapping hummingbird replaces
  spinners while something works, and selected tabs, buttons and zones wear its blue-to-violet plumage.

## The island

- **Glass you can see through** (*Settings › Island › Glass*): eight looks to start from (Solid black, Black
  glass, Smoked, Frosted, Tinted window, Liquid Glass, Liquid Clear, Midnight), then every part of it: the glass
  type (including macOS 26's Liquid Glass, and Liquid Clear, which keeps what's behind sharp under a light
  tint), opacity from clear to solid, frost, tint (black, graphite, midnight or any colour), edge highlight,
  gloss, a soft fade or a black header under the notch, text shadow and shadow. A live preview, pinned at the top
  of the page while you scroll, shows it over a web page, code or wallpaper; **Apply** puts it on the island and
  opens the island for a moment so you can see it, and **Default** brings back Hoverbird's own look: Liquid
  Clear at 30%, so you see what's behind the open island. The compact pill stays solid black by default so it
  melts into the camera housing.

  <img src="assets/screenshots/settings-glass.png" alt="Settings › Island › Glass: a live preview over a web page, code or wallpaper, Default · Revert · Apply, and eight looks to start from" width="62%">

- **Wings:** opening, a bird opens its wings and lower body beside the notch — coverts, secondaries, then the
  primaries fanning out, with real feather detail — and then the island's glass fills out from the bird itself
  until the bird has become the island. A few loose feathers drift down as it settles. Closing runs it backwards
  and folds the wings into the notch. Prefer a plain spring? *Settings › Island › Motion* still has iPhone,
  Smooth and Snappy; Reduce Motion uses the plain spring too.
- **Opening:** hover the notch, flick the pointer to the top edge for an instant open, or swipe down
  with two fingers (up to close). The pill grows slightly as the pointer approaches. **Pin** keeps it open.
- **Opens to what you were just doing:** after a copy, Clipboard; while media plays (or in the app that's
  playing), Home; while an AI agent works on your prompt (or in the app it runs in), AI Usage; after a
  screenshot, Capture; after a download, Shelf; a tab you picked stays picked. The newest wins: a copy, a
  screenshot or a picked tab counts for ten minutes, media while it plays, an agent while it works. Urgent
  things (a banner, a ringing timer, an agent that needs you) still come first. *Settings › General* can turn
  it off; then *Remember last tab* decides, as before.
- **Header:** Windows · Pin · Lock · Awake · Calendar · Camera · Connections · **Settings** (always last).
- **Tabs:** Home · Shelf · Clipboard · Capture · Notifications · Timer · Notes · AI Usage · Shortcuts ·
  Monitor. Tab buttons share the space beside the notch.
- **Top bar** (*Settings › Top bar*): a switch for every tab and button. What you turn off leaves no gap; the
  rest close up, and with every button on they narrow a little so they still fit beside the notch. A small
  preview, pinned at the top, shows the bar before you press **Apply**; **Default** turns everything back on.

  <img src="assets/screenshots/settings-top-bar.png" alt="Settings › Top bar: the preview without Shortcuts and Lock, switched off and not applied yet; a switch for every tab left of the notch and every button right of it; Default · Revert · Apply" width="62%">

- Can hide itself from screenshots and screen sharing (*Settings › Island*).

## Live Activities

One primary activity wraps the camera; a second floats as a detached bubble, iPhone-style. Priority:
recording → timer done → a meeting about to start → banners and pills → microphone muted → an AI agent that needs you → timers →
focus → iPhone orders → iPhone Live Activities → next meeting → stopwatches → working AI agents → music
→ Awake.

## Media

- **Now Playing** for every app — Music, Spotify, browsers, web apps, video players — through the bundled
  MediaRemote adapter (needed since macOS 15.4). Lyrics and a visualizer.
- **Live video:** while a video plays, the artwork becomes the video itself. The player is found through
  Accessibility, with motion detection as a fallback. Streaming services that use DRM (Netflix, Prime
  Video, Apple TV, Disney+ and others) and learning platforms show the artwork and episode details instead.
  Safari (27.2 and later, Safari web apps such as YouTube too) stops drawing a video whose window isn't in
  front, so while you're in another window the island shows the video's thumbnail and goes live again as
  soon as the picture moves; Picture in Picture keeps drawing, and the island mirrors it live.
- **Not Playing:** when nothing plays, Home shows a clean card (with Resume when a paused player remains).
- YouTube controls work in the background and from other desktops.

## Cinema mode

For Netflix, Prime Video and other streaming services (Settings › Cinema).

- **Quiet full screen:** while a video plays full screen, the island stays a plain black notch and
  notification banners wait. Leaving full screen shows "N notifications while you watched". A ringing
  timer, a recording or a nearly empty battery still show.
- **Player controls:** hover the notch for ±10 s, play/pause, Skip intro (or recap, or the next episode),
  mute and full screen, plus time left and when it ends. The controls use the player's own shortcuts and
  buttons, so they work while the app is in the background.
- **What's playing:** the movie or episode's real title, its key art and the time. Netflix tells macOS only
  "Netflix", its icon and no time, so Hoverbird reads the player itself: its controls through Accessibility
  in the Netflix web app or a browser (whenever they're on screen — the time keeps counting from there),
  the page directly in the Theater, and the title's public page on netflix.com for the picture. Other services
  in a browser or web app: the poster named on the title's public page (once per title, no cookies); a site's
  own logo is never shown as the picture.
- **Theater, the whole screen (1.54:1):** macOS keeps every full-screen app below the notch, in a 16:10
  area. "Full 1.54:1" moves what's playing into Hoverbird's own window over the whole display, beside
  the notch too, the way VLC's full screen works: the same title, at the same second, still playing.
  Netflix and Prime Video play there with FairPlay. You sign in once per service and stay signed in, even
  where a site would forget you at quit (Settings › Cinema can sign you out) — JioHotstar by scanning its QR
  code with your iPhone, no OTP; Netflix's "Who's watching?" is answered with your profile; the Theater never
  asks for your Mac's password. Leave with Esc (it works
  even when another app has the keyboard), the Exit and Minimize buttons in the top-left corner (they fade
  away while you watch and come back when you move the pointer, use the trackpad or press a key), or the
  island; A changes the picture, and a note under the notch says what it trims.
  When an episode ends and Netflix lands on the next one, it starts by itself — but not when Netflix asks
  "Are you still watching?". When you leave, what you came from gets the episode and the second you reached:
  the Netflix web app or a Safari tab opens that episode at that second, so Netflix counts what you watched in
  the Theater; an app that lets macOS move its player is moved to that second. Exit leaves it paused there;
  closing the mini player carries on playing.
- **"Watch in the Theater?":** when a film or an episode plays on a streaming service (its app, a web app
  or a browser tab), the island offers to move it into the Theater — one click and it carries on there at
  the same second, paused where you were watching. It shows over full-screen video too and stays while the
  pointer is on it. Left unanswered, it asks again 5 minutes later; carrying on after a pause asks sooner
  (never within a minute of the last time), and after you leave the Theater it waits 5 minutes, or asks as
  soon as you press Play again after a pause. Not now leaves that service alone for an hour. Not for
  trailers, YouTube, Apple TV+ or courses; Settings › Cinema can turn it off. The island keeps the poster it showed — the Prime Video app's
  poster stays in the Theater, where the website offers only its logo.
- **Picture-in-picture (the mini player):** leave the full-screen Theater (Esc or the Minimize button), or just
  switch to another app or swipe to another Space, and the film keeps playing in a small window that floats over
  everything and stays fixed to the screen while Spaces slide past, like the iPhone's. Drag it
  anywhere: let go more than halfway past an edge and it tucks to a sliver there (hover to peek, click to pull
  it back), less and it springs back inside. Resize it from any edge or corner, where the resize arrows show even
  while you're in another app — the picture fills it, cropped evenly, never with bars — mute it (on sites with
  their own mute button, such as JioHotstar, that button is pressed too, so the site agrees), click the picture
  to go back to full screen (a click on the edge never does), or close only the floating window — the film
  carries on where you were watching it. It applies to OTT films only; YouTube never uses the Theater.

  <img src="assets/screenshots/cinema-mini-player.png" alt="The mini player over an editor: play/pause, ±10 s, mute, expand, close and the time" width="49%"> <img src="assets/screenshots/cinema-mini-shapes.png" alt="The mini player resized tall, square and wide; the picture fills every shape" width="49%">

- **Fit / Fill / Smart / Stretch + Zoom:** like VLC. On the Theater's 1.54:1 screen a 16:9 show: Fit keeps
  the whole picture (thin bars); Fill zooms ×1.16 (about 7 % trimmed per side); **Smart** (the default)
  splits the difference — about 4 % trimmed per side and 8 % taller; Stretch trims nothing and makes it
  16 % taller. The Netflix web app and the Prime Video app can't be resized by other apps, so choosing a mode
  there moves the video into the Theater — from the Prime Video app straight to the same title, at the same
  moment. Players that keep their video in a 16:9 frame (Prime Video) are handled too. Nothing needs to be set
  up: playing in Safari, Brave or Chrome (JioHotstar, for one), a mode moves the video into the Theater as well,
  at the same second. Only to keep a browser's own full screen do the modes need its hidden developer option
  "Allow JavaScript from Apple Events" (Settings › Cinema says where it is).

  <img src="assets/screenshots/cinema-theater-modes.png" alt="The same 16:9 film in the Theater in Fit (bars above and below), Fill, Smart and Stretch, with the note under the notch saying what each trims">

  A note under the notch says what each mode trims, and the border of the test film shows it: Fit keeps every
  edge, Fill and Smart trim the sides, and Stretch keeps the width but makes the round sun a little taller.

<p align="center"><img src="assets/screenshots/settings-cinema.png" alt="Settings › Cinema: full-screen video, the Theater (open a service, reuse your browser sign-in, sign out of all) and the picture modes with Zoom" width="62%"></p>

## AI & Voice

Hoverbird can think and listen, on your Mac. It uses the AI built into macOS (Apple's on-device model, macOS 26
with Apple Intelligence on) and Apple's on-device speech recognition: free, offline, and nothing leaves the Mac.
Everything is in *Settings › AI & Voice*: whether the model is ready, *Use AI in Hoverbird*, *Talk to Hoverbird*,
the speech language (English first), the microphone and **Try voice**. Hoverbird listens with the Mac's own
microphone unless you pick the system's: Bluetooth earbuds then stay out of call mode, so your music keeps playing
clearly and listening starts at once.

### Ask Hoverbird

Ask Hoverbird to do something, ask about what's on your Mac, or just talk to it, by voice or by typing:

- **Talk:** hold **Right Option**, say what you want, and let go: it happens as you let go. Press Right Option twice
  to keep listening hands-free, and once more when you're done. Right Option pressed with another key (⌥-letters,
  shortcuts) is left alone.
- **Type:** click the **Ask field at the bottom of Home** (under the player; Home is a little taller for it, so the
  player and its card don't move) and type right there. Tapping Right Option puts the caret in the same field (the
  island opens on Home). Ask lives in Home: there's no Ask button or section anywhere else, answers show in Home
  (from another section the island switches to Home for the answer, then goes back), and no box or window opens. As you type, the field says what Return will do (“↩ Start a 10 min timer”) and
  shows an example Tab fills in (↑↓ show another); Esc or a click elsewhere stops typing, and your app gets the
  keyboard back.

What you can ask:

- **Go somewhere:** “show notifications”, “what's my AI usage?”, “open clipboard”, “open shortcuts settings”.
- **Timers, notes and to-dos:** “start a timer for 10 minutes”, “start a stopwatch”, “cancel the timer”, “keep a
  note of call the bank tomorrow”, “add buy milk to my to-dos”.
- **Coffee:** “enable coffee”, “keep my Mac awake for 2 hours”, “let my Mac sleep”.
- **Capture:** a screenshot of an area, a window or the full screen (or copied), record an area or the full screen,
  “stop recording”, “copy text from the screen”, “pick a colour”.
- **Windows:** “put this window on the left”, “make this window fill the screen”, “put Safari on the left and Notes
  on the right”, “split Safari and Notes”, “arrange all windows”, “put this window back”.
- **Apps:** “open Safari”, “launch Xcode”, “open WhatsApp”, “open System Settings”, “open YouTube” (web apps you
  added to the Dock from Safari count too). “quit Spotify” and “close Safari” quit the app the normal way (if it has
  unsaved work, the app asks you itself); “force quit Chrome” and “quit all apps” ask first, in the island. “switch
  to Xcode”, “go to Slack” and “show WhatsApp” bring the app forward, onto its own full-screen Space if it's in
  full screen. Hoverbird's own sections keep their names: “open notes”, “open calendar” and “open camera” open the
  island's; say “open the Notes app”, “Apple Notes” or “launch Calendar” for Apple's apps. “close”, “close it” and
  “stop” still just close the island.
- **Full screen and split screen:** “next full-screen app” and “previous full-screen app” go through your
  full-screen apps in Mission Control's order (right after, “next one” works too). “split with Slack” puts the
  front window and Slack side by side; “put Xcode next to Safari” does the same for two apps; “split screen” puts
  the front window beside the next full-screen app. An app that isn't open opens first, and a window in full screen
  on another Space comes out of full screen onto this desktop.
- **Camera:** “take a picture” or “take a selfie”: the mirror shows in the island, a 3-second countdown, then the
  photo. “record a 10 second video” or “record a video for 2 minutes”: the time left shows in the island, and
  “stop” ends it early (“record a video” records until you say stop; 10 minutes at most). Photos and videos go to
  your capture folder, with Open and Show in Finder in the island. “turn on the camera mirror” and “turn off the
  camera” work too; “record my screen” is still a screen recording.
- **Controls:** “mute the mic”, “pause the music”, “next song”, “pin the island”, “run shortcut Morning Routine”.
- **Settings by voice:** “turn on coffee by default”, “set the text clipboard limit to 30”, “how full is my
  clipboard?”. Lowering a clipboard limit deletes the oldest items of that kind, so Hoverbird asks first.
- **Several at once:** “start a 25 minute timer and turn on coffee”, “pause the music, then show notifications”.
- **Anything else:** “how are you?”, “what's playing?”, “how long is left on my timer?”, “write a polite reply
  saying I'm running late”, “what's 15% of 2,400?”, “who wrote Hamlet?”. The answer appears in the island as it's
  written, with where it came from and a Copy button. Hoverbird remembers the last few questions for five minutes,
  so “and tomorrow?” works.
- **Answers, in the island:** “what did I miss?” (your notifications, most important first: codes, money and calls
  before offers), “latest email”, “latest WhatsApp messages”, “how's my Mac?” (CPU, memory and temperature, and
  what's using them), “what's on?” (Coffee, the voice key, the microphone, the pinned island, and which keyboard
  shortcuts are set).

Email and messages come from the notifications Hoverbird already shows (Mail, Gmail in your browser, Slack,
WhatsApp, Messages and any other app), so *Settings › iPhone & Notifications* needs to be on. With **AI in
Notifications** on, questions about your notifications and messages go there: “what did I miss?”, “summarize
the unread ones”, “mark all as read”, “read my WhatsApp messages one by one”, “delete the offers”. The
Notifications tab opens with the result.

How it understands you: Hoverbird's own rules know most requests and act instantly. Anything else goes to Apple's
on-device model (with *Use AI in Hoverbird* on), which works out whether you want Hoverbird to do something,
want to chat, or are asking a question of fact. Things to do are picked only from what Hoverbird can really do,
and if the model's guess would change something, Hoverbird asks “Did you mean…?” first: click Do it, or just say
“yes” or “no”. Chat is answered on your Mac. Questions of fact go to **Apple Intelligence's larger model on
Apple's Private Cloud Compute** once you've set it up: say or type “set up Apple's cloud model” (or “create the
Apple shortcut”), or use *Settings › AI & Voice › Apple's cloud model › Set Up…*. Hoverbird makes a tiny shortcut,
“Hoverbird Ask”, and hands it to Shortcuts, where macOS asks you once to Add Shortcut (no app can add a shortcut
without that); a pill in the island says when it's ready. “Is Apple's cloud model set up?” and “turn off Apple's
cloud model” work too. (Apple doesn't let apps hand a question to Siri itself; this is the way in it offers.) Without it, those questions are answered on
your Mac, with a note saying so. Neither model browses the web, so live news, scores and prices aren't known.
Answers are shown, never spoken. Turn Ask Hoverbird, its voice key, the tap or the Home field off in
*Settings › AI & Voice*.

**Something it can't do yet?** The island says “Hoverbird can't do that yet”, with a few things it can do.
Requests it couldn't do are kept in a small log on your Mac (the last 200); clear it in
*Settings › AI & Voice › What Hoverbird can't do yet*. A **Report** button that sends such a request to Hoverbird's
developer, only when you click it, is built in but switched off in releases until the developer's report service is
live (see [privacy](privacy.md)).

### Smart Actions

Do something useful with text you copied or picked on screen, right in the island:

- **Summarize** (long texts too, a part at a time) and **Explain** (also error messages and code).
- **Translate** with Apple's on-device translator: Hindi, French, Spanish, Japanese, Chinese and more. A language
  downloads once in *System Settings › General › Language & Region › Translation Languages*; Hoverbird takes you there.
- **Rewrite:** fix the writing, shorter, formal or friendly.
- **To-dos & dates:** the tasks, dates and names in the text; one click adds the to-dos to Notes.
- **Say** or **Type** what you want instead: “turn this into a polite email to my manager”, “translate it to Hindi”,
  “what's the main risk here?”.
- Results stream in; **Copy**, **Paste** into the app you were in, **Read aloud**, or **Save to Notes**.

Ways in: the ✨ at the top of a Clipboard card (text, links, and images: their text is read first), **Capture › Ask about
Screen** (⌃⌥S: drag over anything), or **hold ⌃⌥T** and say what to do with what you copied last.

The model is small: it's good at short jobs (summaries, rewrites, questions about a text) rather than long reasoning,
and it reads up to about 1,600 words at a time.

### AI in Notifications

The ✨ **Ask AI** button at the top of the Notifications tab (always there, even when the list is empty) asks *What do you want to do?* Tap a choice, or **Say** or **Type**
anything about your notifications, and it happens at once:

- **Summarize** all of them, the unread or important ones, one message, or everything from someone (“what did Alex
  say?”, “summarize WhatsApp”): one short line per person or app, the urgent ones first.
- **Important first:** every notification ranked, with why (code, call, money, meeting, security, *for you*,
  message, email, delivery, offer).
- **Read one by one** (all, the unread or the important ones), or just the first, last, middle or second one, with
  Next and Previous. **Read aloud** if you like. Reading never marks anything read.
- **Explain** a message: who it's from, what it's about and whether you need to do anything.
- **Mark** read or unread: everything (“mark all as read”), one, a kind (“the offers”), or everything from certain
  people (“mark messages from Alex and Sam as read”). **Undo** puts each back as it was.
- **Show** the read or unread ones, the OTPs, missed calls, offers; **count** them (“how many unread do I have?”).
- **Delete** one (“delete this one”, “delete the last one”) at once, or several after you confirm (“clear all”,
  “delete everything from Shop”).
- **Open** one, or ask anything else (“is anyone waiting for a reply from me?”).

Choosing, showing, marking and deleting work instantly, by rules; summaries, explanations and answers use Apple's
on-device model.

**Inside a notification**, the ✨ is about that one only: **Summarize this**, **Explain**, **Read aloud**, **Mark
read**, **Open** in its app and **Delete**, and anything you say or type about it (“what does it want?”, “is it
important?”, “delete it”). Say “all”, someone's name or a kind (“the offers”) to reach the other notifications, or
tap **All notifications** for the whole list's choices. Turn it off in *Settings › AI & Voice › Notifications*.

## AI Usage

A live view of how much AI you use, read from the logs your tools already keep on your Mac.

| Source | What Hoverbird reads |
|---|---|
| **Claude Code** (terminal, VS Code, JetBrains, Claude Desktop) | `~/.claude/projects` transcripts; running sessions from `~/.claude/sessions` |
| **Codex** (ChatGPT plan) | `~/.codex/sessions` rollouts, including the plan's rate-limit windows |
| **Gemini CLI** | `~/.gemini/tmp/*/chats` recordings |
| **Grok CLI** | `~/.grok/sessions` usage summaries |
| **API accounts** | OpenRouter (credits, spend), OpenAI (organization admin key: spend, tokens), DeepSeek (balance) |

- **Limits:** the 5-hour and weekly windows with reset times and a *pace marker* (where you'd be at an even
  pace). Without live limits, the current 5-hour window is estimated from your activity.
- **Live limits (opt-in):** the exact numbers Claude Code shows in `/usage` — read with Claude Code's own
  sign-in, read from the Keychain the same way Claude Code reads it. Codex and Grok CLI work the same way with their sign-ins.
- **Sessions (the island's middle card):** every running session by name — Claude Code's own name such as
  `downloads-0f`, and its title — *Working*, *Idle* or **Needs you** (waiting for a permission or an answer),
  with what it's doing, its subagents and tokens; then the sessions that ended in the last two days.
- **Tasks (island):** every session with its tokens, cost, prompts, calls, active time and model.
- **One session (tap it):** tokens in / out / cached, cost at API prices, its share of today's tokens, a chart
  over its run and its models; **Prompts** (each one with its time, duration, tokens and cost), **Calls**
  (every model call), **Tools** (how often it used each tool, recent commands, pages and searches) and
  **Files** (what it edited, how many it read); plus when it started and how long it ran, project, branch,
  app, subagents, tool and API errors, times you stopped it, compactions, thinking time, effort, permission
  mode and version. Tools and files come from the session's Claude Code log, read only while you look at it.
- **Privacy:** the eye button (or *Settings › AI Usage*) hides prompts, commands, project, file and session
  names; the numbers stay.
- **AI Usage window (⤢):** **Tasks** (every prompt you gave an agent, with how long it ran, its tokens and
  approximate cost; subagent calls are credited to the prompt that started them), **Sessions** (a time log
  with active time, tasks, tokens and cost), **Models**, **Projects** and a **Log** of every call. Everything
  exports to CSV.
- **Closed island:** an agent that needs you takes over; a working agent shows its timer; 📌 keeps the
  tightest limit's percentage visible.
- **Alerts:** 50 / 80 / 95 % of a limit, "runs out at this pace", limit reached, limit reset, and
  "finished" when an agent stops after working a while.
- **Costs** are estimates at public API prices (on a flat plan you don't pay them). Prices can be
  overridden in `ai-pricing.json`. Claude calls are deduplicated by message and request id, because Claude
  Code writes one row per content block.

## Focus, timers & stopwatches

- **Timers and stopwatches:** run as many as you like. One gets the big ring, several become rows. The
  closed island shows the next to finish with a "+N" count.
- **Focus:** Pomodoro sessions — focus, short break, long break every N sessions — with auto-start options,
  a chime, today's focus minutes, a day streak and a 7-day chart. The closed island shows a ring and the
  time left.
- **Focus sounds:** brown, pink and white noise and ocean swells, generated on the Mac.
- **Eye breaks:** optional 20-20-20 reminders, skipped while you're away from the Mac.

## Notes

- A to-do list and a quick note in the island. Tick to-dos off right there; ＋ and ✎ open a small glass
  panel under the notch for typing.
- The island itself never takes the keyboard, so it can't steal focus from your app. Esc or a click
  elsewhere closes the panel.
- Ticked to-dos clear themselves after a day. Stored only on your Mac.

## Camera

- A mirror on every tab. Hover it to **record** a video (with sound — the mic is on only while recording),
  take a full-resolution **photo**, or go **full screen** (real macOS full screen, with a self-timer,
  mirroring, fit / fill and keyboard shortcuts).
- Always starts with your **Mac's camera**. When an iPhone is nearby (Continuity Camera), a switch on the
  mirror moves the picture to the iPhone — tagged with its name — until the camera turns off. If the iPhone
  leaves, the mirror falls back to the Mac's camera.
- Or ask: “take a picture”, “record a 10 second video” (Ask Hoverbird shows the mirror, counts down, and shows
  the result in the island with Open and Show in Finder).

## Capture & screen tools

- **Screenshots** of a selection, a window or the full screen (the system `screencapture`).
- **Screen recording** of a selection or the full screen with ScreenCaptureKit (HEVC), optional system
  audio and microphone, click highlights and a 3-2-1 countdown.
- **Copy Text** (⇧⌘2): drag over anything on screen — a video, an image, an error dialog — and its text is
  copied, using Apple's on-device Vision.
- **Scan QR:** QR codes and barcodes. **Pick Color:** the system loupe, copied as hex.
- **Ask about Screen** (⌃⌥S): drag over anything, then summarize, explain, translate or rewrite its text
  ([Smart Actions](#smart-actions)).
- Results go to the clipboard, the Shelf, or both.

## Clipboard

- History of text, links, colours, images and files, with pinning and filters. ⌘C ⌘C or ⌃⌥C opens it.
- Password managers and concealed items are skipped.
- **Clean links:** tracking parameters (`utm_*`, `fbclid`, `gclid`, YouTube / Spotify `si`, X `s`/`t`…)
  are removed when you copy a link.
- **Paste as plain text** (⌃⌥V) in any app, restoring your rich clipboard afterwards.
- **Smart Actions** (✨ on a card): summarize, explain, translate or rewrite it, or pull out its to-dos
  ([Smart Actions](#smart-actions)).

## Notifications & iPhone

- Mirrors notification banners — including those your iPhone forwards — into the island and a
  Notifications tab that stays in sync with Notification Center.
- Read a notification in full, open it, mark it read, copy it or its one-time code, open its link, clear
  it or mute its app.
- **Ask AI** (✨): summarize, prioritize, read one by one, explain, mark or clear by voice or typing
  ([AI in Notifications](#ai-in-notifications)).
- Order, delivery and ride updates become a persistent activity with the stage and a live ETA: food
  (Swiggy, Zomato, Uber Eats, EatClub, Zepto Café…), quick commerce (Instamart, Blinkit, Zepto, Amazon Now,
  Flipkart Minutes, FirstClub, BB Now…), rides (Uber, Ola, Rapido, Namma Yatri…), parcels (Uber Parcel,
  Rapido Parcel, Ola Parcel, Porter…) and shipments (Amazon, Flipkart…). A service inside an app (Swiggy's
  Instamart, Uber Eats) is its own order, so two orders from one app show side by side.
- **Steps:** each order shows the step it's on, in the steps its kind of app has: food (placed, preparing,
  the delivery partner at the restaurant, picked up, on the way, arriving, at your door, delivered), quick
  commerce (packing, packed, on the way…), rides (finding a driver, assigned, arriving, arrived, on trip,
  almost there), parcels (pickup, picked up, on the way) and shipments (shipped, out for delivery, stops
  away, a missed delivery). A banner tells each new step once, with the app's own words and a progress bar;
  turn it off in *Settings › iPhone & Notifications*. Steps only move forward, so a late or repeated message
  can't send an order back; a new driver or "finding another partner" does, and a missed delivery can be
  tried again.
- **The app's own colours:** an order's banner, its countdown in the closed island, the bubble and its card
  in Notifications use the app's colours (Swiggy orange on black, Zomato red, Blinkit yellow and green,
  Zepto purple, Uber black and white…); other apps get a plain look for their kind of order. Only order
  updates get them: offers and ads from these apps stay plain notifications and never start an order, and an
  ad that comes with a real update is left out of the coloured banner. With two orders on, the island shows
  the one arriving soonest and the next one in the bubble.
- iPhone Live Activities that macOS shows in the menu bar are mirrored too. A delivery or ride app's Live
  Activity sets its order's ETA, so the countdown follows the app when the order runs late or early;
  apps without one fall back to the ETA in their notifications. When the app ends its Live Activity after
  the arrival time, the order shows as delivered.
- **Arrival alert:** 5 minutes before a delivery or ride arrives, the island pops a banner with a sound, once
  per order (again only if it's delayed past the lead time and comes close again). In a ride it tells you
  when the drop-off is near. When the app's own notification says it's close, that notification (with its
  OTP) is the alert. Change the minutes or turn it off in *Settings › iPhone & Notifications*.
- iPhone-only Shortcuts can run on the iPhone through iPhone Mirroring.

## Meetings, microphone & camera

- **Mute the microphone** for every app at once with ⌃⌥M or the menu bar. A red **Muted** shows in the
  closed island while an app uses the muted mic, and it stays muted if you switch microphones.
- A pill when another app turns on a camera (and optionally the microphone).
- **Meeting alerts:** shortly before a meeting (10 minutes by default, *Settings › Live Activities*) and
  again when it starts, a card pops out of the island with the title, the time and a one-click **Join**
  for Zoom, Meet, Teams, Webex and FaceTime links. It shows over a full-screen film too, never over the
  lock screen; the pointer on it keeps it.

## Windows

Everything lives inside the island (the first header button on the right). No other window opens unless you
click **Expand**, which opens the larger panel where you left off.

- **Snap:** 12 layouts — halves, top & bottom, thirds, ⅔ + ⅓, quarters and more. Click a zone and the front
  window glides there (⌃⌥ shortcuts too). The line above names the zone you point at; **Restore** puts it back.
- **Arrange:** choose how many windows share the screen (**Split** 2–6) and a layout for that many, then click
  windows in the list in the order you want them — the first goes into zone 1, the next into zone 2, and so on
  (every zone shows its number). Click a window again to take it out; picking one more than the layout holds
  adds a zone. To reorder, drag a zone onto another or click two zones to swap them; click a zone and then a
  window to put that window there. **Auto-fill** fills the empty zones with your front-most windows, and
  **Arrange** moves them — after that, each swap moves the real windows too. **Expand** shows the same choice
  larger, with live pictures of the windows.
- **Apps:** every open app; hover to quit one, or **Quit All** (click twice) with Force Quit for apps that wait.
- Hold the Windows button for quick actions (halves, fill, centre, restore, side by side, quarters, Quit All).
- Or ask: “split with Slack”, “put Xcode next to Safari”, “split screen”, “next full-screen app”, “quit
  Spotify” (see Ask Hoverbird).

## Devices & files

- **Batteries:** this Mac and every connected accessory, Apple-widget style — AirPods left / right / case,
  with charging state and low-battery warnings. Optional alerts when this Mac is charged to your level or
  running low.
- **Connectivity:** the header's Wi-Fi icon opens a Connectivity section inside the island, like Calendar:
  network name, signal, band, IP address and speed, Personal Hotspot, Ethernet and VPN, plus connected
  Bluetooth devices with their batteries.
- **Downloads:** a finished download shows in the island and lands on the Shelf.
- **Drives:** a pill when a drive connects; eject it from the menu bar.
- **Shelf:** drop files on the notch to keep them handy; AirDrop and share from there.

## Monitor

Live CPU (performance and efficiency clusters, frequency, temperature), GPU, memory pressure, power and
I/O — read with no admin rights. A detailed window has per-core load, every temperature sensor, power per
component, disk and network graphs and a process table.

## Awake

Keep the Mac awake for a while, until a time, or indefinitely — optionally with the display on, or with
the lid closed (asks for your administrator password and restores itself automatically). **⌃⌥A** turns it
on or off from anywhere (change it in Settings › Awake); the coffee button's name tag and menu show it. If
Hoverbird starts while lid-close sleep is still off (it was updated or crashed in lid-closed mode), Awake carries
on with the lid closed and the island asks once: **Restore Sleep** or **Keep It Off** (remembered).

## Calendar & weather

Your agenda, the time, and the local weather; an activity before your next meeting.

Meetings come from the macOS Calendar app: add Google, Outlook or other accounts — with Calendars
switched on — in System Settings › Internet Accounts (*Missing a meeting?* under an empty day opens it).
Opening the section asks macOS to fetch changes right away, and every five minutes Hoverbird asks it to
catch up if its copy is stale, so a meeting added or moved shortly before it starts still gets its alert.
