# Changelog

All notable changes to Hoverbird are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Hoverbird uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.3.2] — 2026-12-25

### Added

- **Arrival alert for deliveries and rides:** 5 minutes before your Swiggy, Zomato, Uber or other order or
  ride arrives, the island pops a banner with a sound. Once per order; set the minutes or turn it off in
  *Settings › iPhone & Notifications*. In a ride it tells you when the drop-off is near. When the app's
  own notification is what says it's close, that notification (with its OTP) is the alert. A shipment's
  "by 9 PM" delivery window doesn't alert.
- **More delivery, ride and parcel apps:** EatClub, FirstClub, Amazon Now, Amazon Fresh, Flipkart Minutes,
  Zepto Café, Swish, Licious, KPN Fresh, Country Delight, Uber Parcel, Rapido Parcel, Ola Parcel, Porter
  and others join Swiggy, Instamart, Zomato, Blinkit, Zepto, Uber, Rapido and Ola. A service inside an app
  (Swiggy's Instamart, Uber Eats, Uber Parcel, Amazon Now, Flipkart Minutes) is its own order, so a Swiggy
  food order and an Instamart order show side by side.
- **Order updates in the app's own colours:** an order's banner, its countdown in the closed island, the
  bubble and its card in Notifications look like the app: Swiggy orange on black, Zomato red, Blinkit
  yellow and green, Zepto purple, Uber black and white, and Instamart, Uber Eats, Rapido, Ola, Namma Yatri,
  Amazon, Flipkart, bigbasket, EatClub, Porter, McDonald's and Domino's in theirs. Other apps get a plain
  look for their kind of order.
- **A banner for every step of an order:** preparing, the delivery partner at the restaurant, picked up,
  out for delivery, arriving, at your door, delivered, in the steps each kind of app really has: quick
  commerce packs and sends, a ride goes from finding a driver to the trip and the drop-off, a parcel from
  pickup to drop, a shipment from shipped to out for delivery. Apps that skip steps skip them here too, and
  a new driver or "finding another partner" goes back a step. Each step shows once, with the app's own
  words and a progress bar; turn it off in *Settings › iPhone & Notifications*.

### Changed

- **Order countdowns follow the app's Live Activity.** When a delivery or ride app shows a Live Activity on
  your iPhone (mirrored to the Mac's menu bar on macOS 26), its ETA now drives the order's countdown, so
  delays and early arrivals show up as they happen. A notification's older "in 20 min" no longer overwrites
  it, and the Live Activity no longer shows twice in the island. When the app ends its Live Activity after
  the arrival time, the order shows as delivered.
- With two orders on, the island shows the one arriving soonest, and the next one in the bubble.
- Offers, ads and questions like "Hungry again?" from delivery and ride apps stay plain notifications and
  never start an order. When a real order update comes with an ad, the update counts, but the ad is left out
  of the coloured banner.

### Fixed

- **"Watch in the Theater?" comes back.** It used to come only the first time a title played, so after leaving
  the Theater you had to pick a Theater picture in the island to go back. Now it keeps offering while a film or
  an episode plays outside the Theater, until you say Not now: again 5 minutes after one you didn't answer, sooner
  when you carry on after a pause, and as soon as you press Play again after leaving the Theater.
- **The next episode plays in the Theater.** When an episode ended, Netflix counted down and landed on the next
  one, but it waited there. Now it starts by itself, unless Netflix asks "Are you still watching?".
- **Netflix carries on where the Theater stopped.** Leaving the Theater left Netflix on the episode you started
  from, and pressed Play there, so episodes watched in the Theater were sometimes not counted and Continue
  Watching went back to the old one. Now the app or Safari tab you came from gets the episode and the second you
  reached: Exit leaves it paused there, closing the mini player carries on playing.
- **What you type in the Ask field always shows.** Sometimes the words you typed in the Ask field at the bottom of
  Home didn't appear, though Return still asked the right thing. Now the field checks, as you type, that your words
  can be seen; if they can't, it puts them right back, and the field shows them itself until it can.
- Order times: "1 hr 10 mins" is 70 minutes (it was read as 10), "by 9 PM" without minutes is understood,
  "5 mins ago" or "waiting for 2 min" is no longer taken for the time left, and "Arriving in 12 mins" shows
  as on the way rather than arriving. "Placed at 7:10 · arriving by 7:45" counts down to 7:45, and "reached
  your location in 35 minutes" (how long it took) isn't read as 35 minutes to go.
- A notification about an app's next order no longer lands on its previous, delivered order.

## [1.3.1] — 2026-12-21

### Fixed

- **Ask Hoverbird no longer quits when you stop it while it listens.** Esc, the ✕ button, Right Option with another
  key, picking another section, clicking the Ask field or turning Ask off while the listening view showed made
  Hoverbird quit. Now listening just stops: the island closes (or goes back to the section it was on), or stays
  open when you picked another section or the Ask field.

## [1.3.0] — 2026-12-20

### Added

- **Hoverbird thinks and listens, on your Mac.** A new *Settings › AI & Voice* page: Apple's on-device model
  (macOS 26 with Apple Intelligence) and on-device speech recognition, free, offline, and nothing leaves the Mac.
  **Try voice** checks your microphone and language. Hoverbird listens with the Mac's own microphone (or the
  system's, if you choose), so Bluetooth earbuds don't drop your music to call quality while you talk.
- **Smart Actions:** summarize, explain, translate (Apple's on-device translator, Hindi included), rewrite (fix,
  shorter, formal, friendly) or pull out the to-dos and dates of text you copied or picked on screen, or say or type
  your own instruction. On every Clipboard card (✨), in **Capture › Ask about Screen** (⌃⌥S), and by holding
  **⌃⌥T** and saying what to do with what you copied last. Copy, paste, read aloud or save the result to Notes.
- **AI in Notifications:** the ✨ **Ask AI** button at the top of the Notifications tab asks what you want to do; say or type it.
  Summarize everything, the unread or important ones, or someone's messages; rank them by importance; read them one
  by one (or the first, last or middle one) and read aloud; explain one; mark read or unread (all, some, or from
  certain people) with Undo; show the read ones, the OTPs or the offers; count them; open one; delete one at once
  or several after you confirm. The ✨ inside a notification is about that one only: summarize, explain, read
  aloud, mark, open or delete it, or ask anything about it (“is it important?”).
- **Ask Hoverbird:** hold **Right Option**, say what you want and let go, or tap it and type in the Ask field at
  the bottom of Home (Ask lives in Home; answers show there). Timers, notes, to-dos and Coffee; screenshots and
  recordings; windows (“put Safari on the left and Notes on the right”); the mic and music; any section or
  settings page. And answers in the island: what you missed (most important first), your latest email or
  messages, how your Mac is doing and what's switched on. Understood on this Mac and silent, and it asks before
  acting on a guess. Press Right Option twice to keep listening hands-free.
- **Ask Hoverbird answers anything:** chat and everyday questions are answered in the island as they're written, by
  Apple's on-device model; questions of fact can go to Apple Intelligence on Private Cloud Compute after a one-click
  setup (only the question is sent). It understands several requests at once (“start a timer and turn on coffee”),
  takes a spoken “yes” or “no” to “Did you mean…?”, remembers the last few questions, and can turn Awake on by
  default and set clipboard limits. Type in the **Ask field at the bottom of Home**, right in the island (no box
  or window opens; Home grows a little for it, so the player doesn't move). Say “set up Apple's cloud model” (or
  “create the Apple shortcut”) and Hoverbird makes its shortcut for you; macOS asks once to add it.
- **Ask Hoverbird opens, quits and switches apps:** “open Safari”, “launch Xcode”, “open YouTube” (web apps too),
  “quit Spotify”, “force quit Chrome” and “quit all apps” (those two ask first), “switch to Xcode”. Hoverbird's own
  sections keep their names (“open notes” is the island's; “open the Notes app” is Apple's).
- **Split screen and full screen by voice:** “split with Slack”, “put Xcode next to Safari”, “split screen” (the
  front window beside the next full-screen app), and “next full-screen app” / “previous full-screen app” in
  Mission Control's order. Apps that aren't open open first; a full-screen window on another Space comes back to
  this desktop.
- **The camera by voice:** “take a picture” (the mirror shows in the island, then a 3-second countdown) and “record
  a 10 second video” (time left in the island, “stop” ends it, 10 minutes at most), with Open and Show in Finder.
- **“Hoverbird can't do that yet”:** when Hoverbird can't do something, the island says so and offers things it can
  do. Requests it couldn't do are kept in an owner-only log on your Mac (the last 200; *Settings › AI & Voice*
  clears it).

### Fixed

- **A shortcut that opens the island did nothing while the pointer sat on the very top edge of the screen**,
  exactly where you reach for the island. ⌘⇧V (Clipboard) and ⌃⌥S (Ask about Screen) now open it there too.
- **Settings › About named the wrong version:** *Release name* said "Hoverbird 1.0" in every release, and a
  build you made yourself said version 1.0.0 (in Finder too). It now shows the real one ("Hoverbird 1.3.0" in
  this release), and a build of your own carries the newest release it contains, marked "(your build)".
- **Awake stayed off after an update while lid-closed mode was on.** Hoverbird started with a box asking
  "Let your Mac sleep with the lid closed again?", and *On by default* waited until you answered it (and
  "Keep It Off" asked again at every start). Now Awake carries on with the lid closed straight away, and the
  island asks once: **Restore Sleep** (your administrator password) or **Keep It Off**, which is remembered.
- **Ask Hoverbird said “I can't look that up” to questions of fact, or showed Shortcuts' raw error.** Questions
  like “who is…”, “tell me about…” or “contact details of…” now go to Apple Intelligence's cloud model (Private
  Cloud Compute). If Apple's cloud turns a request away, Hoverbird tries once more. If it still can't answer,
  Apple's model on your Mac answers with a short note saying so. Shortcuts' own error banner about that run is
  closed, and both models are told never to make up a phone number, email or street address.

## [1.2.0] — 2026-12-17

### Added

- **Awake can be on by default.** Switch on *Settings › Awake › Turn Awake on by default* (or hold the island's
  Coffee button: *On by default (every start)*) and Awake turns itself on every time Hoverbird starts — at
  login, after a restart and after an update — so updating Hoverbird no longer lets your Mac fall asleep. It
  doesn't turn on lid-closed mode by itself, and on battery it waits while the charge is at or below your
  battery cut-off.
- **A clipboard limit for each kind.** *Settings › Clipboard › History limits* sets how many texts, links,
  images and files Hoverbird keeps (50, 30, 20 and 20 to start). Once a kind is full, each new copy replaces
  the oldest one of that kind, so a run of copied links never pushes out your text. Pinned items don't count
  and are never removed.
- **A small note when a kind fills up**, at the very bottom of the Clipboard section: yellow from 70%, orange
  when it's full, with how many are saved and where to raise the limit. Click it to open the setting. With
  one kind's filter on, its count reads like *21/30*.

### Changed

- The single *History size* slider is replaced by the limits for each kind. When you update, a kind that
  already holds more than its new limit gets a limit that fits it, so nothing is deleted.

## [1.1.2] — 2026-12-12

### Fixed

- **Update Now was nowhere to be seen.** *What's New* opened a separate update window, and Hoverbird — which
  runs without a Dock icon — often put it behind other apps or on another desktop, so the button to install
  the update never showed up. Everything is now in *Settings › About › Updates*: **Check for New Releases**,
  then what's new in the release, then **Update Now** right below it, with the progress in the same place.
  The island's *What's New* and the menu bar's *Update Hoverbird…* open that page.
- **Skipped a version or two? What's New shows everything you're getting**, newest first — not only the
  notes of the newest release.

## [1.1.1] — 2026-12-12

### Security

- **A meeting's Join button could open a look-alike website.** Hoverbird treated any link that merely
  *mentioned* a meeting service as a meeting link, so an invitation with a link like
  `https://zoom.us.example.net/…` or `https://example.net/zoom.us/…` got a **Join Zoom** button — and anyone
  can put an invitation in your calendar. Now a link gets a Join button only when its own address is the
  service itself (zoom.us or a part of it such as us06web.zoom.us, meet.google.com, teams.microsoft.com,
  webex.com, facetime.apple.com…); anything else is left alone.

## [1.1.0] — 2026-12-12

### Added

- **Meeting alerts:** shortly before a meeting (10 minutes by default) and again when it starts, a card
  pops out of the island with the title, the time, **Dismiss** and a one-click **Join Zoom** / **Join Meet** /
  Teams / Webex / FaceTime. Before, the next meeting was only a small calendar icon and countdown in the
  closed island — easily hidden behind the "Muted" indicator or a full-screen app — and the Join button
  Settings promised was nowhere to be found. It shows over a full-screen film, never over the lock screen;
  *Settings › Live Activities* turns it off.
- **"Missing a meeting?"** under an empty day opens System Settings › Internet Accounts: the Calendar
  section shows what the macOS Calendar app has.
- `calendarDebug` in tuning.json writes what EventKit gives Hoverbird (access, calendars per kind of
  account, how many events — never titles) to calendar-debug.txt.

### Fixed

- **The Calendar section could say "No events today" with a meeting in the macOS Calendar app:** a
  Hoverbird that had been running for hours showed nothing until it was restarted. Opening the section now
  starts fresh — it reads the calendar list again and asks macOS to fetch changes from Google, Exchange and
  other accounts right away — and every five minutes Hoverbird asks macOS to catch up if its copy is stale.

## [1.0.3] — 2026-12-12

### Fixed

- **A Mac that sleeps a lot could hear about a new version days late, or not at all:** Hoverbird looked
  every six hours, and a look that found no network (just after waking, say) waited for the next one. It now
  looks a minute after the Mac wakes and every hour (asking GitHub only once a day), and a check that fails
  — automatic or *Check Now* — is tried again after 10 minutes, then 20, 40, 80, at most every two hours,
  until one works.
- **The island's alerts went by too fast:** the alert about a permission macOS switched off stayed 20
  seconds and came only once per run, so it was easily missed. It now stays a minute (as long as the pointer
  is on it) and comes back half an hour later while the permission is still off, until you press *Later*.
  The update offer stays 30 seconds instead of 15.

## [1.0.2] — 2026-12-12

### Added

- **Hoverbird tells you when macOS switches off a permission it had** — after an update or a reinstall
  signed differently, a reset in System Settings, or macOS itself — instead of features quietly stopping (the
  Netflix poster reads the playing title with Accessibility; without it the island just showed the Netflix
  tile). The island names what's off, what it's for and why, with **Fix**, which opens the setup screen; the
  menu bar menu has Fix too. Permissions you never gave are never mentioned, *Later* isn't repeated for the
  same ones, and *Settings › Permissions* turns it off.

### Fixed

- **Allowing Reminders (or Calendars) in Settings › Permissions did nothing visible:** macOS granted it, but
  the row never ticked off, every *Allow* asked again, and the reminders didn't show until Hoverbird restarted —
  EventKit kept reporting the status from before the grant. What macOS answered now counts right away, in the
  setup screen, the agenda and the reminders.

## [1.0.1] — 2026-12-11

### Changed

- **The one-line installer doesn't replace a Hoverbird you built yourself without asking:** macOS ties
  Hoverbird's permissions to the key a copy is signed with, and your build is signed with your own key — so
  swapping it for the release silently switched off everything that needs a permission (the Netflix
  poster, the live video, the camera…) until every permission was granted again. It now explains that and
  asks first; `HOVERBIRD_REPLACE_OWN_BUILD=1` replaces it anyway. Keep your own build up to date with
  *Update Now* (it builds new releases from source) or `./Scripts/build.sh --install`.

### Added

- **See whether everyone has what you have:** for a build you made yourself, *Settings › About › Updates*
  now says whether it's the same as the latest release, has changes that aren't released yet (newer commits
  or uncommitted ones), or is made from commits that aren't on GitHub. `./Scripts/release-status.sh`
  compares your installed Hoverbird with the latest release and lists anything users don't have yet, and
  `./Scripts/build.sh --install` points it out when you install such a build.

## [1.0.0] — 2026-12-10

### Added

- **Hoverbird updates itself:** when a new version is out, the island says so — *What's New* shows its
  release notes and **Update Now** downloads it, checks it's signed with Hoverbird's release key, swaps it in
  and restarts, in under a minute, with your settings and permissions kept. *Later* reminds you in three
  days, *Skip This Version* doesn't; it's also in the menu bar menu and *Settings › About › Updates*. If you
  built Hoverbird yourself, Update Now builds the new release from source instead (signed with your own
  identity; it offers to install Apple's Command Line Tools), and builds from source now hear about new
  releases too.
- **Install with one command, or from a disk image:** `curl -fsSL https://github.com/prashanth-manchikatla/Hoverbird/releases/latest/download/install.sh | bash`
  downloads the latest release, checks it and opens Hoverbird — no dragging, no *Open Anyway*. Each release
  also has **Hoverbird-*version*.dmg** to drag onto Applications.
- **Slack messages in the island, even while Slack for Mac is closed:** when an app is on both your iPhone and
  this Mac, macOS shows its notifications only from the Mac app — so while Slack for Mac was closed, no Slack
  message reached the Mac at all, not even the ones your iPhone got. Hoverbird now keeps Slack running in the
  background, hidden (Slack's own `--startup` mode), and opens it again, hidden, 20 seconds after it quits (at
  most three times in ten minutes; never while the Mac shuts down). Teams, WhatsApp, Discord, Telegram, Signal
  and Messenger can be kept open the same way. *Settings › iPhone & Notifications › Chat apps*. Slack's own
  notifications must be allowed in System Settings › Notifications › Slack.
- **The island opens to what you were just doing:** hover it after copying something and it opens Clipboard;
  while media plays, or right after you switch to the app that's playing, Home; while an AI agent works on your
  prompt, or when you switch to the app it runs in (VS Code, Cursor, a terminal, Claude, ChatGPT), AI Usage; after
  a screenshot or recording, Capture; after a download, Shelf; and a tab you picked yourself stays picked. The
  newest of these wins — a copy, a screenshot or a tab you picked counts for ten minutes, media while it plays,
  an agent while it works. Something urgent (a banner, a ringing timer, an agent that needs you, the Theater
  offer) still opens its own section first. *Settings › General › Open the section for what you did last*
  turns it off.
- **AI sessions in the island:** the AI tab's middle card lists your sessions by name (Claude Code's
  `downloads-0f` and its title) — running ones with what they're doing, then recent ones — and **Tasks** now
  lists every session with its tokens, cost, prompts, calls, active time and model. Tap one to see all of it:
  tokens in, out and cached, cost at API prices, its share of today, a chart over its run, models, every prompt
  with what it cost, every call, and — for Claude Code, read from its log when you open it — the tools it used,
  the files it edited, its recent commands, pages and searches, its subagents, tool and API errors, times you
  stopped it, compactions, thinking time, effort, permission mode and version, with buttons to bring its app
  forward or show its log file. An eye button in the tab hides prompts, commands, file and session names for
  screen sharing (numbers stay).
- **"Watch in the Theater?":** when a film, an episode or a documentary starts playing on a streaming service —
  in its app (Prime Video), a web app (Netflix) or a browser tab (JioHotstar in Safari) — the island offers,
  once, to move it into the full-screen Theater. **Watch in Theater** opens the same title there at the same
  second and carries on playing, and pauses it where you were watching so only one plays; **Not now** leaves
  that service alone for an hour. It waits a few seconds of steady playback, shows even while the video is full
  screen, and stays put while the pointer is on it (the island doesn't open under it). Never for trailers,
  previews or ads, YouTube, Apple TV+ or course videos. *Settings › Cinema* can turn it off.
- **Glass you can see through:** *Settings › Island › Glass* has eight looks to start from (Solid black, Black
  glass, Smoked, Frosted, Tinted window, Liquid Glass, Liquid Clear, Midnight) and every part of the glass:
  type (including macOS 26's Liquid Glass, and Liquid Clear, which keeps what's behind sharp under a light tint),
  opacity from clear to solid, frost, tint colour, edge highlight, gloss, a soft fade or black header under the
  notch, text shadow, compact pill and shadow. A live preview shows it over a web page, code or wallpaper and
  stays pinned at the top of the page while you scroll. Changes wait for **Apply**, which puts them on the island
  and opens it for a moment so you can see the result; **Revert** drops them, and **Default** fills in
  Hoverbird's own look.
- **Top bar settings:** a Settings button, always last on the right of the island's top bar, and a new
  *Settings › Top bar* page with a switch for every tab and button (the tab switches moved here from
  *Settings › Island*). Whatever you turn off leaves no gap; with every button on they narrow a little so they
  still fit beside the notch. A preview, pinned at the top, shows the bar before you press **Apply**; **Default**
  turns everything back on.
- **Cinema picture-in-picture:** leave the full-screen Theater (Esc or Minimize) and the film keeps playing in a
  small window that floats over everything and follows you between Spaces, like the iPhone's. Drag it anywhere:
  let go more than halfway past an edge and it tucks to a sliver there (hover to peek, click to pull it back),
  less and it springs back inside. Resize it from any edge or corner, where the resize arrows show even while
  you're in another app (the picture fills it), mute it, click the picture to go back to full screen (a click on
  the edge never does), or close just the floating window — the film carries on where you were watching it.
  OTT only; YouTube never uses the Theater.
- **Wings:** the island opens like a bird spreading its wings — real feathers, coverts to primaries, with the
  lower body and tail — then the island's glass fills out from the bird until it becomes the island; closing
  folds it back into the notch. It's the new default; *Settings › Island › Motion* keeps the plain springs.
- **A bird all the way through:** the hummingbird hovers in empty sections (Home when nothing plays,
  Clipboard, Shelf, Notifications), a small flapping hummingbird replaces spinners while something works
  (an AI agent, syncing, loading, quitting apps), loose feathers drift as the island opens, and selected
  tabs, buttons and zones use the hummingbird's blue-to-violet plumage.
- **Cinema mode** for Netflix, Prime Video and other streaming services: quiet island and held
  notifications during full-screen video ("while you watched" summary), ±10 s / Skip intro / mute /
  full-screen controls with time left, the full-screen **Theater** that uses the whole 1.54:1 screen
  beside the notch, and VLC-style Fit / Fill / **Smart** / Stretch with zoom (Smart, the default, covers
  the screen with the smallest change; in the Theater, A changes the picture and a note says what it trims).
- Cinema shows the movie or episode's real title, key art and time left for Netflix (in its web app, a
  browser or the Theater) — Netflix itself tells macOS only "Netflix" and no time.
- **Windows › Arrange picks and orders your windows:** split the screen into 2–6 (new 4-, 5- and 6-window
  layouts), click the windows in the order you want them (zone 1, 2, 3…), and swap zones by dragging one onto
  another or clicking two. The island and the Expand panel share the same choice.
- **Every permission on one screen:** the first-run setup now lists everything Hoverbird uses — camera,
  microphone, calendars, reminders, location, Bluetooth, the Downloads and Desktop folders, controlling Music,
  Spotify and your browser, Accessibility and Screen Recording — with one **Allow All** button. macOS still
  shows its own Allow for each one (Accessibility and Screen Recording are switches in System Settings); the
  list ticks itself off, and each feature turns on as soon as it's allowed. *Settings › Permissions* shows the
  same checklist, with Allow All and **Open the setup screen**.

### Changed

- **Clear glass by default:** a new install's island is Liquid Clear at 30% — what's behind the open island
  stays visible under a light tint, with the glass's edge, a little gloss, a soft fade under the notch and a text
  shadow that keeps labels readable. The closed pill stays solid black. Looks you've already applied stay as they
  are; **Default** in *Settings › Island › Glass* now brings back this look.
- The coffee (Awake) button shows its keyboard shortcut — **⌃⌥A** unless you changed it in *Settings › Awake* —
  on its name tag, its tooltip and its menu.
- Tests: a regression suite for features that work today — moving a title into the Theater at the same second
  (Prime Video, Netflix, JioHotstar), Netflix's player, picture modes, the live mirror's frozen-picture check,
  timers, Awake and ⌃⌥A, batteries, connection speeds and order tracking — plus the Theater offer and posters.

- **Windows now lives inside the island:** Snap (12 layouts), Arrange and Apps open in the island instead of a
  separate panel. Only **Expand** opens the larger panel, on the same tab.
- **New app icon — Midnight Glass:** a glass hummingbird hovering at the island, glowing on deep midnight blue,
  on the macOS icon shape. The menu bar glyph is the same hummingbird. The icon's source is now an SVG
  (`Resources/Icon/AppIcon.svg`) built by `Scripts/make_icons.sh`.
- New README banner and social preview in the Midnight Glass style.
- Cinema: the Exit and Minimize buttons in the full-screen Theater fade away after a few seconds of watching,
  like a video player's controls, and come back as soon as you move the pointer, scroll or swipe on the
  trackpad, or press a key. They stay while the pointer is on them, a click where they faded away doesn't
  close anything, and Esc still leaves at any time.

### Fixed

- **Open** on a notification in the island did nothing for Slack (and any app whose notifications Notification
  Center groups): Hoverbird pressed the group — which only expands it — and took that as opened. It now expands
  the group, opens that exact notification (Slack goes to the message), and makes sure the app comes to the
  front, unhiding it if it runs in the background. Notification Center no longer pops back open over the app
  afterwards.
- Some Netflix titles showed the plain Netflix tile on the island instead of their poster — in the Theater and
  in a browser or web app alike: Hoverbird stopped reading the title's public page as soon as the words
  "og:image" and "og:title" had arrived, which for some titles was in the middle of the picture's tag, so the
  picture's address was cut off. It now reads on until both tags are whole.
- Prime Video in the Theater showed the website's logo (or the plain "Prime Video" tile) on the island, not the
  film's poster: the website gives Now Playing only its 152–196 px home-screen icon, which Hoverbird took for a
  picture of the film. A website's icon (up to 256 px square) is no longer taken for one, and a title moved into
  the Theater keeps the poster and name the island showed for it (the Prime Video app's), for as long as the
  Theater shows that title.
- Streaming services in a browser or web app other than Netflix (Prime Video's website, and others whose title
  page names its poster) showed no poster on the island: Hoverbird now reads the page's poster, once per title,
  from the public page you're on (no cookies). Pages that build everything with scripts (JioHotstar) name none
  there; their poster shows once the title has played in the Theater, which reads the live page.
- A film's or song's picture could turn into the app's icon: when an update from macOS's Now Playing left the
  picture out — meaning it hadn't changed — Hoverbird read it as "no picture". It now keeps the picture until
  macOS says it's gone. Now Playing updates that arrived in pieces could also be lost when a piece ended in the
  middle of a letter such as "é".
- Moving a title from a browser or web app into the Theater sometimes opened the service's home page instead of
  the title, when that window hadn't been read through Accessibility yet; Hoverbird now asks once more first.
- YouTube's live picture on the island went black as soon as you switched to another window. Safari 27.2
  (installed Dec 7; Safari web apps such as YouTube use it too) stops drawing a video whose window isn't in front,
  and the island kept showing that last, dark frame. When the picture stops moving while the video plays, the
  island now shows the video's thumbnail, and it goes live again the moment the picture moves (back in front, or
  in Picture in Picture, which keeps drawing).
- Clicking the open island's top bar could open the menu of the app behind it instead — e.g. VS Code's Help menu,
  which sits under the Home tab, drawn over the island. With the Wings animation and a glass drawn without blur
  (Liquid Clear, Solid), macOS let clicks through the island's glass and only its icons and text caught them, so
  a click beside a tab's icon reached the menu bar below. Now every point of the open island takes the click,
  from the moment it starts opening; around the closed island nothing changes.
- With another app's menu open (say VS Code's Window menu), moving to the island switched that app to the menu
  under the island's top bar, which then covered the island and took the click. Opening the island now closes
  that app's open menu, as Esc would, and while you're on the island any app menu that opens over it closes at
  once, which also ends that app's menu tracking.
- `Scripts/setup-signing.sh` works with Homebrew's OpenSSL 4 (it now uses macOS's own `openssl`).
- Windows › Snap: pointing at a zone on the left or top of a layout lit up — and named — a different zone, while
  a click still snapped to the zone under the pointer. The highlight now always matches the zone you point at,
  in the island and in the Expand panel.
- Pressing play after a video is already full screen now quiets the island too.
- The connectivity button now shows Wi-Fi, hotspot, Ethernet, VPN and Bluetooth details inside the
  island instead of in a separate popover.
- Cinema: choosing Fit / Fill / Stretch while watching in the Netflix web app did nothing — the web app
  can't be resized by other apps, so the choice now moves the video into the Theater, where it applies.
- Cinema: after an update, the Theater asked for the Mac's login password again and again (WebKit kept an
  encryption key in the Keychain, tied to each build). The Theater now keeps its own key and never uses
  the Keychain.
- Lyrics are no longer looked up (by title, on lrclib.net) for movies and shows.
- AI Usage never repeats a Keychain read you denied or that timed out; only Refresh asks again.
- The island's top was cut off while a streaming service played: a portrait poster (Prime Video's) made
  the artwork, and with it the player, taller than the island. The artwork now keeps its usual size.
- Cinema: Fill, Smart and Stretch zoomed Prime Video's picture inside its 16:9 frame instead of filling the
  screen. Players that clip their video to a frame are now handled (and restored for Fit).
- Cinema: "Full 1.54:1" from the Prime Video app opened Prime Video's home page; it now opens the same title
  and resumes at the same moment.
- Cinema: the Theater could not be left — Esc counted Prime Video's sliders as typing, and when macOS gave
  the keyboard to another app the Theater still covered the screen. Esc now always leaves (from anywhere),
  and a Leave Theater button appears in the top-left corner.
- Cinema: the Theater asked to sign in again after every restart (Amazon / Prime Video India signs in with
  cookies that end at quit) and showed Netflix's "Who's watching?" — sign-ins are now kept and your Netflix
  profile is picked for you.
- Cinema: moving Netflix into the Theater started paused, at Netflix's own bookmark; it now continues at
  the same second, playing. The Theater no longer opens in Fit (its picture is the same as normal full
  screen), and picture modes no longer resize the trailer in a page's header.
- Cinema: with JioHotstar (or anything else) playing in Safari, Brave or Chrome, Fill, Smart and Stretch asked
  for a hidden browser setting ("Allow JavaScript from Apple Events", which Safari only turns on with Touch ID
  or your password). Nothing needs to be set now: choosing a mode moves the video into the Theater, at the
  same second, still playing — JioHotstar signs in there once by scanning its QR code with your iPhone.
- Cinema: the Theater is a separate browser, so streaming services asked you to sign in there again — a second
  login that counts as another device on your plan (JioHotstar's Super plan allows only two at once). With
  "Reuse my browser sign-in" (Settings › Cinema) and Full Disk Access granted once, the Theater reuses the
  sign-in you already have in Safari — its cookies and, for sites that keep their token in the page such as
  JioHotstar, that page storage too — so the service sees one browser and one device, with no extra login.
  Hoverbird only reads the streaming site you open, never changes your browser, never reads any Keychain, and
  never asks for your Mac's password. Reusing a Chrome or Brave sign-in is coming next.
- AI Usage showed the Claude plan you signed in with (Pro after an upgrade to Max); the plan now comes from
  the account profile Claude Code keeps current.
- Copy OTP missed a code followed by a full stop or a comma ("Your code is 482913. Don't share it.").
- Cinema: in the full-screen Theater, moving the pointer to the top of the screen — towards the island or the
  Exit / Minimize buttons — could shrink the film into the mini player by itself. Over an app that is itself
  full screen (the Netflix web app, Prime Video…), macOS reveals that app's menu bar when the pointer touches
  the top and makes it the active app, which looked like you switching apps. The Theater now stays as it is and
  keeps the keyboard; it still becomes the mini player when you really leave (another app, another Space, Esc
  or Minimize). The same reveal no longer brings a floating mini player back to full screen either.
- Cinema: with "Reuse my browser sign-in" on, the island lost the film's title, time left and the Fit / Fill /
  Smart / Stretch picker as soon as the film moved into the Theater. That sign-in is kept in memory only, and for
  such a session macOS reports what's playing without naming the app (as it does for private browsing); Hoverbird
  now recognises it as the Theater's, so the island shows the same Cinema controls as before.

### Security

- **Hoverbird is signed with the hardened runtime**, with only the entitlements its features use. Before,
  any program on your Mac could start Hoverbird with an injected library and use Hoverbird's permissions
  (Accessibility, Screen Recording, Camera, Full Disk Access…). Everyone running 1.0.0-beta.1 should update.
- The Theater, a browser without an address bar, now keeps to the service you opened in it: a link you
  click to another site opens in your browser (a few at most), an ad's redirect, a script's click or a link
  into an app doesn't open at all, sign-in pages show their real address, and pages can't use the camera,
  the microphone or your location. A page that keeps crashing is no longer reloaded forever.
- The Theater keeps sign-ins that sites end when Hoverbird quits only if you turn that on (*Settings ›
  Cinema*); it used to keep them for 30 days, Amazon's included. If Prime Video signs you out of the
  Theater after this update, sign in again and tick "Keep me signed in", or turn the setting on.
- With *Show on lock screen* on, the whole island — clipboard, notifications, notes, AI prompts, Shortcuts,
  camera — worked over the lock screen. While your Mac is locked it now shows only what's playing, timers
  and charging, and it trusts "unlocked" only when the login session agrees.
- One-time codes copied with Copy OTP — and a copied notification that contains one — are marked
  concealed, so clipboard histories don't keep them (Hoverbird's own never does), they stay on this Mac,
  and they're cleared from the clipboard after 90 seconds. Open Link opens only web and mail links.
- Exported diagnostics, which the bug form asks for, included notification text and, for Safari, your
  recent page titles, and were also written at every launch. They're now written only when you export them,
  mask your name, this Mac's name, your Wi-Fi network and devices, e-mail and IP addresses, phone numbers
  and long numbers, show Notification Center only as structure, and list only the playing app's playback
  menus.
- Hoverbird's folders are readable only by you, and the files older versions left readable by others are
  tightened.
- Other apps can no longer make Hoverbird show permission prompts or write diagnostics (two distributed
  notifications it used to accept).
- App Transport Security is back on; only local network names (the YouTube Music companion app on
  `localhost`) may use plain HTTP, and `http://` artwork is fetched over HTTPS.
- Shelf › Compress no longer reads a file name starting with "-" as an option of `zip`; running a shortcut
  through iPhone Mirroring stops typing as soon as another app takes focus; Awake's administrator commands
  are fixed strings; the weather request sends a coarser location.
- Releases: built from a signed tag on `main` after checks and tests, with build-provenance and SBOM
  attestations, by a build job that can't write to the repository, and immutable once published. CodeQL,
  a weekly check of vendored code, and pinned GitHub Actions. *Settings › About › Updates* tells you when a
  newer release exists.
- Local signing identity: its keychain stays locked and off your search list except while `build.sh` signs,
  a build no longer falls back to ad-hoc signing when the identity can't sign, and a build in a git
  worktree uses the main checkout's identity.
- The hardened runtime refuses old-style virtual-camera plug-ins (DAL: older OBS, Camo, Snap Camera), so
  those cameras no longer appear in the mirror; Camera Extensions still do.

## [1.0.0-beta.1] — 2026-11-25

The first public beta. Hoverbird grows out of [boring.notch](https://github.com/TheBoredTeam/boring.notch)
into an iPhone-style Dynamic Island for the MacBook notch.

### Added

- **The island:** black glass with adjustable tint, optional macOS 26 Liquid Glass, glass rim and
  iPhone-style springs; proximity growth, instant open at the top edge, two-finger swipes and pinning.
- **Live Activities:** one primary activity around the camera and a detached bubble, with a single
  priority order for recordings, timers, banners, meetings, orders, media and more.
- **AI Usage:** limits, tokens, tasks, sessions, running agents and alerts for Claude Code, Codex,
  Gemini CLI and Grok CLI, plus OpenRouter, OpenAI and DeepSeek API accounts; opt-in live limits; an AI
  Usage window with charts and CSV export.
- **Focus:** Pomodoro sessions with breaks, streaks, generated focus sounds and 20-20-20 reminders.
- **Notes:** to-dos and a quick note in the island, with a non-activating panel for typing.
- **Camera:** photos, video with sound and real full screen; always starts with the Mac's camera, with a
  one-click switch to a nearby iPhone (Continuity Camera).
- **Capture:** screenshots, ScreenCaptureKit recording, Copy Text (on-device OCR, ⇧⌘2), Scan QR and Pick
  Color.
- **Clipboard:** history with pinning and filters, clean links, paste as plain text (⌃⌥V).
- **Notifications & iPhone:** mirrored banners with a reader (open, copy one-time codes, mark read,
  clear), order and ride tracking, mirrored iPhone Live Activities, Shortcuts on the iPhone.
- **Meetings:** system-wide microphone mute (⌃⌥M) with a "Muted" indicator, camera-in-use alerts,
  one-click Join.
- **Windows:** snap layouts, a live arrange mini-map, quit and force-quit apps.
- **Devices & files:** accessory batteries (AirPods per bud), connectivity, battery alerts, download
  and drive islands.
- **Monitor:** CPU per cluster, GPU, memory, power and temperatures without admin rights.
- **Media:** the playing video inside the artwork, DRM-aware fallbacks and reliable YouTube controls.
- Tabs can be hidden, and tab buttons size themselves to the space beside the notch.
- Builds with only the Command Line Tools (`Scripts/build.sh`), with optional stable signing
  (`Scripts/setup-signing.sh`).

### Changed

- Media commands go through the bundled MediaRemote adapter (required since macOS 15.4).
- The open island is wider to fit more tabs.

### Fixed

- The media helper process no longer lingers after Hoverbird quits.
- The island no longer stays open when a stale popover or automation state blocked it from closing.

### Removed

- boring.notch's Sparkle updater, XPC helper and Xcode project (Hoverbird builds with `Scripts/build.sh`).

[Unreleased]: https://github.com/prashanth-manchikatla/Hoverbird/compare/v1.3.2...HEAD
[1.3.2]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.3.2
[1.3.1]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.3.1
[1.3.0]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.3.0
[1.2.0]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.2.0
[1.1.2]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.1.2
[1.1.1]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.1.1
[1.1.0]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.1.0
[1.0.3]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.0.3
[1.0.2]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.0.2
[1.0.1]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.0.1
[1.0.0]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.0.0
[1.0.0-beta.1]: https://github.com/prashanth-manchikatla/Hoverbird/releases/tag/v1.0.0-beta.1
