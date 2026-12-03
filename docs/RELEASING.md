# Releasing Bellcote

Releases are built by [`.github/workflows/release.yml`](../.github/workflows/release.yml) on a GitHub-hosted macOS 26 runner with Xcode 26. Pushing a `vX.Y.Z` tag:

1. builds a universal (arm64 + x86_64) release `Bellcote.app` with `CFBundleShortVersionString = X.Y.Z` and `CFBundleVersion` = the workflow run number,
2. signs it with your **Developer ID Application** certificate, with the hardened runtime and a secure timestamp,
3. notarizes the app with Apple and staples the ticket to it, then packs it into `Bellcote-X.Y.Z.dmg`, signs the dmg, notarizes and staples that too (two submissions, so the app inside the dmg opens offline),
4. zips the stapled app as `Bellcote-X.Y.Z.zip` and writes `SHA256SUMS.txt`,
5. signs the zip with your Sparkle **EdDSA** key and writes `appcast.xml` (one item: this version) for in-app updates,
6. publishes a GitHub Release for the tag with those four files and generated release notes,
7. opens a pull request that points `Casks/bellcote.rb` at the new version and dmg checksum.

Pull requests that touch the pipeline (and manual "Run workflow" runs) do a **dry run**: the same build and packaging, ad-hoc signed, using no secrets and publishing nothing. Its `appcast.xml` has no EdDSA signature. The unsigned packages are kept as a workflow artifact for 7 days. The dry run also reports in the job summary which release secrets are still missing.

## Before the first release

What only the repository owner can do, in order:

1. Fix the GitHub Actions billing problem, so CI and the release workflow can run at all.
2. Join the Apple Developer Program (paid) and create a **Developer ID Application** certificate ([below](#exporting-the-developer-id-certificate)).
3. Create an App Store Connect API key for notarization (option A below).
4. Make the Sparkle key pair and back up the private key ([below](#sparkle-update-keys)).
5. Add the secrets and variables listed under [One-time setup](#one-time-setup), and allow Actions to open pull requests.
6. Protect `master` (Settings → Branches): require a pull request and a passing CI run before merging.
7. Run the release workflow by hand once ("Run workflow"): it is a dry run, and its job summary lists any secret that is still missing.
8. Tag `v1.0.0` and follow [Cutting a release](#cutting-a-release), including `scripts/verify-release.sh`.

## One-time setup

### 1. Secrets

Add these under **Settings → Secrets and variables → Actions → Secrets** (repository secrets). The release fails at the first step with a list of what is missing.

| Secret | What it is |
| --- | --- |
| `MACOS_CERTIFICATE_P12_BASE64` | Your *Developer ID Application* certificate **and its private key**, exported as `.p12` and base64-encoded (see below). |
| `MACOS_CERTIFICATE_PASSWORD` | The password you set when exporting the `.p12`. |

For notarization, set **one** of these two groups. The API key is recommended because it is not tied to your Apple ID password and can be revoked on its own.

**Option A: App Store Connect API key (recommended)**

| Secret | What it is |
| --- | --- |
| `APPLE_API_KEY_P8_BASE64` | The `AuthKey_XXXXXXXXXX.p8` file, base64-encoded. |
| `APPLE_API_KEY_ID` | The key ID (the `XXXXXXXXXX` part, also shown next to the key). |
| `APPLE_API_ISSUER_ID` | The issuer ID (a UUID shown at the top of the Keys page). |

Create the key at [App Store Connect → Users and Access → Integrations → App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **Developer** role. Apple lets you download the `.p8` only once.

**Option B: Apple ID with an app-specific password**

| Secret | What it is |
| --- | --- |
| `APPLE_ID` | The Apple ID email of your developer account. |
| `APPLE_APP_SPECIFIC_PASSWORD` | An app-specific password from [account.apple.com](https://account.apple.com) → Sign-In and Security → App-Specific Passwords. |
| `APPLE_TEAM_ID` | Your 10-character Team ID (Membership details on developer.apple.com). |

**Sparkle updates**

| Secret | What it is |
| --- | --- |
| `SPARKLE_PRIVATE_ED_KEY` | The Sparkle EdDSA **private** key, exactly as `generate_keys -x` exports it (one base64 line). See [Sparkle update keys](#sparkle-update-keys). |

### 2. Variables

Under **Settings → Secrets and variables → Actions → Variables**:

| Variable | What it does |
| --- | --- |
| `SPARKLE_PUBLIC_ED_KEY` | **Required for a release.** The matching EdDSA **public** key. `build.sh` writes it to `SUPublicEDKey` in `Info.plist`. It is not secret, which is why it is a variable. Without it the app is built with the updater switched off. |
| `MACOS_SIGN_IDENTITY` | *Optional.* The full identity name, e.g. `Developer ID Application: Your Name (TEAMID1234)`. Only needed if the `.p12` holds more than one Developer ID certificate; otherwise it is detected. |
| `RELEASE_BUILD_NUMBER` | *Optional.* The build number (`CFBundleVersion`) of the release, e.g. to keep it equal to another build of the same version. Without it the workflow's run number is used. Sparkle compares build numbers, so raise it for every release. |

### 3. Let Actions open the cask pull request

**Settings → Actions → General → Workflow permissions**: tick **Allow GitHub Actions to create and approve pull requests**. Without it the release still succeeds; the `cask/vX.Y.Z` branch is pushed and you open the pull request by hand.

## Exporting the Developer ID certificate

You need a paid Apple Developer Program membership. A *Developer ID Application* certificate is different from the *Apple Development* certificate that `build.sh` uses locally.

1. If you do not have one yet: Xcode → Settings → Accounts → your team → **Manage Certificates…** → `+` → **Developer ID Application**. (Or create it at developer.apple.com → Certificates.)
2. Open **Keychain Access** → *login* keychain → **My Certificates**. Find `Developer ID Application: <name> (<TEAMID>)` and expand it to check that a private key sits under it. Without the key the certificate cannot sign.
3. Right-click the certificate (not the key) → **Export…** → format **Personal Information Exchange (.p12)** → set a strong password. That password is `MACOS_CERTIFICATE_PASSWORD`.
4. Base64-encode it onto the clipboard and paste it as `MACOS_CERTIFICATE_P12_BASE64`:

   ```bash
   base64 -i DeveloperID.p12 | pbcopy
   ```

5. Do the same for the API key if you use option A:

   ```bash
   base64 -i AuthKey_XXXXXXXXXX.p8 | pbcopy
   ```

6. Delete the exported `.p12` (and keep the `.p8` somewhere safe, such as your password manager). Never commit either file.

## Sparkle update keys

Sparkle accepts an update only if `appcast.xml` carries an EdDSA signature that matches the `SUPublicEDKey` built into the *installed* app (and the new app has the same Developer ID). You make the key pair once, on your own Mac. Never generate it in CI and never commit it.

1. Get Sparkle's tools. The quickest way is the copy SwiftPM already downloaded for this project:

   ```bash
   swift build                       # resolves Sparkle into .build/artifacts
   SPARKLE_BIN="$(dirname "$(find .build/artifacts -type f -path '*/bin/generate_keys' | head -1)")"
   ```

   (Or download `Sparkle-2.x.tar.xz` from [Sparkle's releases](https://github.com/sparkle-project/Sparkle/releases) and use its `bin/`.)
2. Create the key pair. It is stored in your login keychain as *"Private key for signing Sparkle updates"*, and the public key is printed:

   ```bash
   "$SPARKLE_BIN/generate_keys"
   ```

   Running it again prints the existing public key (`generate_keys -p` prints only that). Paste the public key as the **`SPARKLE_PUBLIC_ED_KEY` variable**.
3. Export the private key and paste it as the **`SPARKLE_PRIVATE_ED_KEY` secret**:

   ```bash
   "$SPARKLE_BIN/generate_keys" -x sparkle_private_key.txt
   pbcopy < sparkle_private_key.txt
   rm sparkle_private_key.txt
   ```

4. Back up the private key (for example in your password manager). **If you lose it, installed copies can no longer be updated through Sparkle**; users would have to download a new version by hand once. If it leaks, rotate it (an attacker would also need your Developer ID to ship an update the app accepts): make a new pair, ship a release signed with the *old* key that contains the *new* public key, then switch the secret.

How the feed works: the app's `SUFeedURL` is `https://github.com/ahmetmemiguven/Bellcote/releases/latest/download/appcast.xml`. Each release uploads its own one-item `appcast.xml` ([`scripts/make-appcast.sh`](../scripts/make-appcast.sh)), and GitHub serves the one from the newest non-prerelease release. `sparkle:version` is the build number (the workflow run number), which only grows, so Sparkle always sees the newest release as newer. Marking a release as a *pre-release* keeps it out of the feed.

Privacy: checks are opt-in. `SUEnableAutomaticChecks` is `false`, so Sparkle neither checks nor asks on first launch; users check from the status item menu (*Güncellemeleri denetle…*) or turn on *Güncellemeleri otomatik denetle* there. System profiling is off. See AGENTS.md §5.

## Cutting a release

Before tagging, move the planned changes in [CHANGELOG.md](../CHANGELOG.md) under the new version heading with today's date, and write the release notes in `docs/release-notes/vX.Y.Z.md` (see [v1.0.0.md](release-notes/v1.0.0.md)). Merge that first.

```bash
git checkout master && git pull
git tag v1.0.0
git push origin v1.0.0
```

Follow the run under the **Actions** tab. Notarization usually takes a few minutes per submission, and a release makes two. If Apple rejects the submission, the step prints Apple's log. Tags must be exactly `vX.Y.Z`; anything else fails before building.

The release description starts with GitHub's generated notes. Replace it with the written notes:

```bash
gh release edit vX.Y.Z --notes-file docs/release-notes/vX.Y.Z.md
```

Then check the published files the way a user's Mac will see them. Download the dmg from the release page (so it carries the quarantine flag, like a user's download) and run:

```bash
scripts/verify-release.sh ~/Downloads/Bellcote-X.Y.Z.dmg
```

It checks the Developer ID signature, hardened runtime, secure timestamp, stapled notarization tickets, Gatekeeper's verdict, the bundle identifier and the Sparkle public key. Also open the app once from that dmg on a Mac (or a fresh user account) that has never run Bellcote.

After the release, merge the **chore: update Homebrew Cask to X.Y.Z** pull request so that `brew install --cask ahmetmemiguven/bellcote/bellcote` picks up the new version.

## Homebrew

This repository is its own tap: the cask lives in [`Casks/bellcote.rb`](../Casks/bellcote.rb).

```bash
brew tap ahmetmemiguven/bellcote https://github.com/ahmetmemiguven/Bellcote
brew install --cask ahmetmemiguven/bellcote/bellcote
```

If you later want the short `brew tap ahmetmemiguven/bellcote` without a URL, move the `Casks/` folder to a separate repository named `homebrew-bellcote`. Submitting to the official `homebrew/cask` needs the project to meet Homebrew's notability rules first.

## Bundle identifier

The app is `io.github.ahmetmemiguven.bellcote` (it is based on the GitHub owner, so no domain is needed). It appears in:

- `build.sh` (`BUNDLE_ID`, written to `CFBundleIdentifier`),
- `Sources/Bellcote/State/AppIdentity.swift` (`AppIdentity.bundleID`, also the `Logger` subsystem in `WebController` and `DevEval`),
- `Casks/bellcote.rb` (`uninstall quit` and the `zap` paths),
- the CI and release checks of the built `Info.plist`.

## The dmg window

The dmg opens on a fixed window: a background with an arrow from Bellcote to the Applications link and a hint, with the icons placed on it. `scripts/package.sh` copies `Resources/DMG/background.tiff` and `Resources/DMG/dmg-layout.dsstore` (Finder's `.DS_Store`) into the image, so CI never drives Finder. To change the picture, the window size or the icon positions, edit `scripts/dmg-background.swift` and the matching constants in `scripts/make-dmg-layout.sh`, then run `./build.sh && scripts/make-dmg-layout.sh` on a Mac and commit both files in `Resources/DMG/`. The volume name must stay `Bellcote`, because the `.DS_Store` finds the background through it.
