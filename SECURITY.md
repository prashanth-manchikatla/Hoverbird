# Security policy

Hoverbird uses powerful macOS permissions — Accessibility, Screen Recording, Camera, Microphone,
Automation, Calendars, Location, Bluetooth, and Full Disk Access if you turn on Cinema's *Reuse my browser
sign-in* — and, if you opt in, the sign-in of AI command-line tools to show your usage limits. We take
reports about any of that seriously. How Hoverbird protects those permissions and your data:
[docs/security.md](docs/security.md).

## Supported versions

| Version | Supported |
|---|---|
| Latest release (including betas) | ✅ |
| Older releases | ❌ — please update first |

Hoverbird checks GitHub once a day for a newer release and updates itself when you click Update Now
(*Settings › About › Updates*). Releases are signed with Hoverbird's release key
(`.github/release_certificates`); an update signed with anything else is refused.

## Reporting a vulnerability

**Please don't open a public issue for security problems.** Report them privately through GitHub:

1. Go to the repository's **Security** tab → **Report a vulnerability**
   ([direct link](https://github.com/prashanth-manchikatla/Hoverbird/security/advisories/new)).
2. Describe the issue, the impact, and how to reproduce it. A proof of concept helps.

You can expect an acknowledgement within **3 days** and an assessment within **7 days**. Once a fix is
released we publish an advisory, mention it in the release notes, and credit you, unless you'd rather stay
anonymous.

## In scope

- Anything that lets another app, a website or someone at your locked Mac use Hoverbird's permissions or
  data — for example code running inside Hoverbird, commands Hoverbird accepts from other apps, pages in
  the Theater reaching other sites, the camera or your location, or the island over the lock screen.
- Leaks of data Hoverbird handles: clipboard history, notifications and one-time codes, notes, AI usage
  logs, the Theater's sign-ins (including ones reused from your browser), diagnostics files, or the AI
  sign-ins and API keys used by AI Usage.
- Network requests that send data somewhere [docs/privacy.md](docs/privacy.md) doesn't describe.
- Release integrity: a release that doesn't match its attestation, or a way to publish one that
  bypasses the release workflow's checks.

## Out of scope

- macOS asking for permissions again after an update of an ad-hoc signed build (expected; see
  [docs/building.md](docs/building.md)).
- Other apps running as you reading files in your home folder (a limit of apps that aren't sandboxed;
  see [docs/security.md](docs/security.md#what-hoverbird-stores)).
- Issues in the AI tools themselves, or in macOS.

## Safe harbor

We won't pursue or support legal action against research done in good faith that follows this policy:
test only on your own Mac and accounts, don't access other people's data, give us a reasonable time to fix
an issue before you disclose it, and don't degrade the service of others.
