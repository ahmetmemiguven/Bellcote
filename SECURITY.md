# Security Policy

Bellcote runs a WhatsApp Web session on your Mac, so it has access to your chats. We take reports about anything that could expose messages, session data or your account seriously.

## Reporting a vulnerability

**Please do not open a public issue for security problems.**

Report privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**, or go straight to
<https://github.com/ahmetmemiguven/Bellcote/security/advisories/new>.

Please include:

- What the problem is and what an attacker could do with it.
- Steps or a small proof of concept to reproduce it.
- The Bellcote version (or commit) and macOS version you tested.

Do not include real message contents, phone numbers or session data from your own account. Use a test account if you need to show something.

## What to expect

- We aim to acknowledge a report within 7 days.
- We will keep you updated while we investigate and fix it, and agree on a disclosure date with you.
- With your permission, we credit you in the release notes.

## Scope

In scope:

- Leaks of messages, contacts, media or WhatsApp Web session data (cookies, local storage, keychain items) outside the app.
- Any network traffic from Bellcote other than the WhatsApp Web session itself.
- JavaScript injected into the hidden web view that could be abused, and debug-only tooling (Web Inspector, the dev eval folder) reachable in release builds.
- Problems in how the app bundle is built or signed by `build.sh`.

Out of scope:

- Vulnerabilities in WhatsApp or WhatsApp Web themselves. Report those to Meta through its bug bounty program.
- Issues that need an attacker who already has full control of your unlocked Mac.

## Supported versions

Only the latest release, and the current `master` branch, receive security fixes.
