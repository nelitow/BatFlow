# Releasing BatFlow

Releases are built by `.github/workflows/release.yml` when a `vX.Y.Z` tag is pushed. The workflow signs the app with your Developer ID certificate and the hardened runtime, notarizes and staples it, builds a DMG, checks both with Gatekeeper, signs a Sparkle appcast and publishes the GitHub release. Pull requests and pushes to `main` only build an unsigned app and never publish.

The team ID is never written in the repo. The workflow reads it from the certificate you upload.

## One-time setup

Sign in with the Apple ID that owns the paid Apple Developer account, which isn't the one you use for GitHub. Only the **Account Holder** of the team can create a Developer ID certificate.

### 1. Developer ID Application certificate

1. On your Mac, open **Keychain Access → Certificate Assistant → Request a Certificate From a Certificate Authority…**. Enter the Apple ID e-mail, choose **Saved to disk**, and save `CertificateSigningRequest.certSigningRequest`.
2. Go to <https://developer.apple.com/account/resources/certificates/add>, choose **Developer ID Application** (G2 Sub-CA) and upload the request.
3. Download `developerID_application.cer` and double-click it. It goes into your login keychain, next to the private key from step 1.
4. In Keychain Access → **My Certificates**, right-click **Developer ID Application: Your Name (TEAMID)** → **Export…**. Save it as `DeveloperID.p12` and set a strong password.
5. Check it:
   ```bash
   security find-identity -v -p codesigning | grep "Developer ID Application"
   ```

Xcode can do steps 1 to 3 as well: **Settings → Accounts → Manage Certificates… → + → Developer ID Application**.

### 2. App Store Connect API key (for notarization)

1. Go to <https://appstoreconnect.apple.com/access/integrations/api> (**Users and Access → Integrations → App Store Connect API → Team Keys**). If asked, request API access first (Account Holder).
2. Click **+**, name it `BatFlow notarization`, give it the **Developer** role, and generate it.
3. Download `AuthKey_<KEYID>.p8`. Apple lets you download it only once.
4. Note the **Key ID** from the key's row and the **Issuer ID** shown above the table.

### 3. Sparkle update signing keys

Every update and the appcast are signed with an EdDSA key. Installed copies only accept updates signed with that key, so **back up the private key**. If you lose it, users have to download the next version by hand.

```bash
cd "$(mktemp -d)"
curl -fsSLO https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz
echo "1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  Sparkle-2.10.1.tar.xz" | shasum -a 256 -c -
tar -xf Sparkle-2.10.1.tar.xz

./bin/generate_keys --account batflow          # creates the key in your login keychain and prints the public key
./bin/generate_keys --account batflow -x batflow_sparkle_private_key   # exports the private key to a file
```

You don't need to copy the public key anywhere. CI derives it from the private key and writes it into the app's `Info.plist` as `SUPublicEDKey`. To check that the two match:

```bash
swift /path/to/BatFlow/scripts/sparkle-public-key.swift < batflow_sparkle_private_key
```

This must print the same key `generate_keys` printed.

After you add the secret (next section), store `batflow_sparkle_private_key` in your password manager and delete the file. The copy in your login keychain stays.

### 4. GitHub secrets

Add these in **nelitow/BatFlow → Settings → Secrets and variables → Actions → New repository secret**, or with `gh` from the folder that holds the files:

| Secret | Value |
|---|---|
| `MACOS_CERTIFICATE_P12_BASE64` | `DeveloperID.p12`, base64-encoded |
| `MACOS_CERTIFICATE_PASSWORD` | the `.p12` export password |
| `APP_STORE_CONNECT_API_KEY_P8_BASE64` | `AuthKey_<KEYID>.p8`, base64-encoded |
| `APP_STORE_CONNECT_API_KEY_ID` | the Key ID, e.g. `ABC123DEFG` |
| `APP_STORE_CONNECT_API_ISSUER_ID` | the Issuer ID (a UUID) |
| `SPARKLE_PRIVATE_KEY` | the contents of `batflow_sparkle_private_key` |
| `HOMEBREW_TAP_TOKEN` | *optional*: lets the release update `nelitow/homebrew-tap` (see below) |

```bash
R=nelitow/BatFlow
base64 -i DeveloperID.p12 | gh secret set MACOS_CERTIFICATE_P12_BASE64 -R $R
gh secret set MACOS_CERTIFICATE_PASSWORD -R $R          # paste the password when asked
base64 -i AuthKey_<KEYID>.p8 | gh secret set APP_STORE_CONNECT_API_KEY_P8_BASE64 -R $R
gh secret set APP_STORE_CONNECT_API_KEY_ID -R $R --body "<KEYID>"
gh secret set APP_STORE_CONNECT_API_ISSUER_ID -R $R --body "<ISSUER-UUID>"
gh secret set SPARKLE_PRIVATE_KEY -R $R < batflow_sparkle_private_key
gh secret list -R $R
```

If any of the first six secrets is missing, a tag run fails at its first step, **Check signing secrets**, names the missing secrets and publishes nothing. The current latest release is left alone.

### 5. Homebrew tap

`Casks/batflow.rb` in this repo is the template. Each release fills in `version` and `sha256` and attaches the result to the release as `batflow.rb`.

1. Create the tap once. Homebrew maps `nelitow/tap` to the repo `nelitow/homebrew-tap`:
   ```bash
   gh repo create nelitow/homebrew-tap --public --description "Homebrew casks for BatFlow"
   ```
2. After the first signed release, copy that release's `batflow.rb` into the tap as `Casks/batflow.rb` and push:
   ```bash
   gh repo clone nelitow/homebrew-tap && cd homebrew-tap && mkdir -p Casks
   gh release download v1.1.0 -R nelitow/BatFlow -p batflow.rb -O Casks/batflow.rb
   git add Casks/batflow.rb && git commit -m "batflow 1.1.0" && git push
   ```
3. Optional, so later releases update the tap on their own: create a fine-grained personal access token with **Contents: Read and write** on `nelitow/homebrew-tap` only, and save it as the `HOMEBREW_TAP_TOKEN` secret.
4. Users install with:
   ```bash
   brew install --cask nelitow/tap/batflow
   ```
   The cask sets `auto_updates true`, so `brew upgrade` leaves the updating to Sparkle.

The README and the website already show this command, so create the tap before or right after the first signed release.

### 6. Website (GitHub Pages)

The landing page is `docs/index.html`. Turn Pages on once, serving `main` from `/docs`:

```bash
gh api -X POST repos/nelitow/BatFlow/pages -f "source[branch]=main" -f "source[path]=/docs"
```

You can also do this in **Settings → Pages → Deploy from a branch → main → /docs**. It goes live at <https://nelitow.github.io/BatFlow/>. Then submit `https://nelitow.github.io/BatFlow/sitemap.xml` to Google Search Console and Bing Webmaster Tools.

## Cutting a release

1. Merge the work into `main` and let the **Build (unsigned)** check pass.
2. Tag the commit and push the tag:
   ```bash
   git checkout main && git pull
   git tag -a v1.1.0 -m "BatFlow 1.1.0"
   git push origin v1.1.0
   gh run watch -R nelitow/BatFlow
   ```
3. The run takes about 10 to 20 minutes, mostly waiting on Apple's notary service. When it finishes, the release `v1.1.0` is marked **Latest** with:
   - `BatFlow-macOS.zip`, which `releases/latest/download/BatFlow-macOS.zip` (the README link) and Sparkle download;
   - `BatFlow-macOS.dmg`;
   - `appcast.xml`, the signed Sparkle feed. Apps read it from `releases/latest/download/appcast.xml`;
   - `batflow.rb`, the Homebrew cask for this version.

Notes:

- The app version comes from the tag: `v1.2.3` gives `CFBundleShortVersionString` and `CFBundleVersion` `1.2.3`. Don't edit them in `Info.plist`.
- A tag with a suffix, like `v1.2.0-beta.1`, is published as a **pre-release**. Pre-releases don't become latest, aren't in the appcast and don't update the tap.
- The release is created as a draft and only published once every asset is uploaded, so "latest" never points at a half-uploaded release.
- **If a run fails:** fix the cause (a secret, Apple's service) and click **Re-run jobs**. A draft left by the failed run is reused. If the code needs a change, delete the tag and the draft, then tag the fixed commit:
  ```bash
  gh release delete v1.1.0 -R nelitow/BatFlow --yes   # only if a draft exists
  git push --delete origin v1.1.0 && git tag -d v1.1.0
  ```
- A published release is never overwritten. Tagging a version that is already published fails, so pick the next version.

## Upgrading from 1.0.8 or earlier

1.1.0 changes the bundle ID from `com.antigravity.BatFlow` to `com.nelitojr.BatFlow`. Settings are copied over once at first launch. macOS sees a new app, though, so users have to allow Accessibility again for the Slack badge and re-add BatFlow to Login Items if they had it there. The release notes (`.github/release-notes.md`) and the README say so. Versions up to 1.0.8 have no updater, so everyone downloads 1.1.0 once by hand.

## Local builds

```bash
./scripts/build-app.sh                              # ad-hoc signed, updates off, into build/
SIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh   # hardened runtime, timestamped
build/BatFlow.app/Contents/MacOS/BatFlow --self-test           # one PASS/FAIL line per subsystem
```

`--self-test` reads the SMC and battery, samples per-app CPU time, reads Slack's Dock badge, registers a hotkey, opens the notch panel and starts Sparkle, then quits. With `--self-test-feed <url>` it also loads and verifies an appcast. Adding `--self-test-update` downloads, verifies and installs the update from that feed. `--open-settings` opens the settings panel for screenshots.
