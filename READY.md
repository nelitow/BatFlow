# Release readiness

What's done for the first signed public release (planned as `v1.1.0`) and what's left for the owner. The steps themselves are in [RELEASING.md](RELEASING.md).

## Done

- [x] **Signed release pipeline.** `.github/workflows/release.yml` runs on `v*` tags. It imports the Developer ID `.p12` into a temporary keychain, signs with `--options runtime --timestamp`, notarizes with `notarytool submit --wait` using an App Store Connect API key, staples, builds a zip with `ditto -c -k --keepParent` and a signed, notarized DMG, checks them with `spctl -a -vvv -t exec` / `-t install` / `-t open` and `codesign --verify --strict`, and publishes. Nothing hard-codes a team ID; the identity is read from the imported certificate.
- [x] **Never publishes an unsigned build.** Pull requests and `main` only build an unsigned app (ad-hoc signed) and upload it as an artifact. The old "auto-bump and publish on every push to main" is gone. A tag run checks every signing secret first and fails with the missing names before anything is built. The release is created as a draft and marked latest only after all assets are uploaded.
- [x] **Stable download URL.** The zip is still `BatFlow-macOS.zip`, so `releases/latest/download/BatFlow-macOS.zip` keeps working.
- [x] **Bundle ID** is `com.nelitojr.BatFlow`. On first launch, the five settings (`tempUnit`, `pollingInterval`, `notchOpensOnHover`, `notchHotKeyEnabled`, `showsNotchPower`) are copied once from `com.antigravity.BatFlow`; the old domain is only read. The Accessibility re-grant is explained in the README, `RELEASING.md` and `.github/release-notes.md`, which is added to every release's notes.
- [x] **Version from the git tag.** `scripts/build-app.sh` stamps `CFBundleShortVersionString` and `CFBundleVersion` from `VERSION` (CI passes the tag) or from `git describe`. `Info.plist` holds `0.0.0` as a placeholder.
- [x] **Sparkle 2.10.1** via SwiftPM. The appcast is a release asset at `releases/latest/download/appcast.xml`, so it needs no GitHub Pages. The feed and each update are EdDSA-signed (`SURequireSignedFeed`, `SUVerifyUpdateBeforeExtraction`). The private key only comes from the `SPARKLE_PRIVATE_KEY` secret, and CI derives the public key from it. Settings has **Check for Updates…**. Builds without a key (local, PR) keep the updater off and say so in Settings. The README's "Zero Dependencies" became "Native & Lightweight … a single dependency, Sparkle".
- [x] **Homebrew cask** `Casks/batflow.rb` (passes `brew style`; `brew audit --cask --strict` reports nothing). Each release attaches a filled-in `batflow.rb`, and can push it to `nelitow/homebrew-tap` if `HOMEBREW_TAP_TOKEN` is set.
- [x] **Landing page** `docs/index.html`: download page with title, description, canonical, Open Graph and Twitter tags with `og-image.jpg` (1200×630, a real screenshot), JSON-LD `WebSite` + `SoftwareApplication` (free `Offer`) + `FAQPage`, plus `sitemap.xml`, `robots.txt` and `llms.txt`. The features match the app; it requires macOS 14+ on Apple Silicon. The old concept render, which showed a flow diagram the app doesn't have, was removed.
- [x] **Hardened runtime test** on this Mac, below.

## Entitlements

**None.** `BatFlow.entitlements` is an empty dictionary, and every feature works under the hardened runtime without exceptions:

| Feature | API | Needs |
|---|---|---|
| SMC temperature and power (`TB0T`…, `PSTR`, `PDTR`) | `IOServiceOpen("AppleSMC")` + `IOConnectCallStructMethod` | nothing (the app isn't sandboxed) |
| Battery and adapter | `AppleSmartBattery` IORegistry properties | nothing |
| Power by app | `proc_listallpids`, `proc_pid_rusage`, `proc_pidpath` | nothing (same-user processes) |
| Slack badge | `AXUIElement` on the Dock | the user's Accessibility (TCC) grant, not an entitlement |
| Global hotkey ⌃⌥N | Carbon `RegisterEventHotKey` | nothing |
| Notch panel | AppKit `NSPanel` + SwiftUI | nothing |
| Updates | Sparkle 2, XPC services removed (only needed when sandboxed) | nothing. Sparkle's `Autoupdate` and `Updater.app` are re-signed with the same identity and the runtime, so library validation accepts the framework without `disable-library-validation` |

## Evidence

### Local: hardened runtime, signed with the Apple Development identity

These ran on this Mac at commit `849cedd`, from `/tmp`. Only test instances were started and stopped, by PID. The installed `/Applications/BatFlow.app` wasn't touched. The Sparkle key was a throwaway key generated for the test, never a keychain key. The feed was served from `127.0.0.1`.

```text
$ VERSION=1.0.9 SIGN_IDENTITY="Apple Development: …" SPARKLE_PUBLIC_KEY=<test key> OUT_DIR=/tmp/… ./scripts/build-app.sh
$ codesign -dvv BatFlow.app
Identifier=com.nelitojr.BatFlow
CodeDirectory v=20500 size=2240 flags=0x10000(runtime) hashes=59+7 location=embedded
Authority=Apple Development: <local identity>
Timestamp=13 Dec 2026 at 16:11:55
TeamIdentifier=<local team>
$ codesign -d --entitlements - BatFlow.app
[Dict]
$ codesign -dvv .../Sparkle.framework
CodeDirectory v=20500 size=1127 flags=0x10000(runtime) hashes=28+3 location=embedded
TeamIdentifier=<local team>
$ codesign --verify --strict --deep BatFlow.app
(exit 0)

$ open -n BatFlow.app --args --self-test --self-test-feed http://127.0.0.1:48731/appcast.xml
INFO bundle: com.nelitojr.BatFlow 1.0.9 (1.0.9)
INFO defaults: tempUnit=unset pollingInterval=5 notchOpensOnHover=unset notchHotKeyEnabled=unset showsNotchPower=unset
PASS smc: TB0T=35.30 TB1T=34.70 TB2T=35.30 PSTR=5.26 PDTR=0.00
PASS iokit-battery: battery=59% charger=no in=0.0W system=5.3W battery=-68.7W cycles=100
PASS proc-rusage: 11 apps, top: Terminal, Google Chrome, Slack
INFO accessibility: trusted=false slackRunning=true badge=none
PASS hotkey: test combo ctrl-opt-shift-F19 status=0, app ⌃⌥N status=0
PASS notch-panel: visible=true expanded=true frame={{680, 945}, {696, 384}}
PASS sparkle: started, probe found 1.1.0

$ BatFlow.app/Contents/MacOS/BatFlow --self-test --self-test-feed http://127.0.0.1:48731/appcast-tampered.xml   # started from Terminal, which has Accessibility
PASS accessibility: trusted=true slackRunning=true badge=8
FAIL sparkle: started, probe error: The update feed is improperly signed and could not be validated. Please try again later or contact the app developer.

before: CFBundleShortVersionString=1.0.9
$ open -n BatFlow.app --args --self-test --self-test-feed http://127.0.0.1:48731/appcast.xml --self-test-update
PASS sparkle: started, probe found 1.1.0
PASS sparkle-update: downloaded and verified 1.1.0, installing
after: CFBundleShortVersionString=1.1.0
installed copy: codesign --verify --strict --deep OK
Autoupdate [org.sparkle-project.Sparkle] OK: EdDSA signature is correct for update
```

What this shows:

- `pollingInterval=5` came from the owner's `com.antigravity.BatFlow` domain, so the migration works. The other keys were never set there.
- With the new identity, the app isn't yet in the Accessibility list, so `trusted=false` is expected. Started from Terminal, it inherits Terminal's grant, and the hardened-runtime process then reads Slack's Dock badge (`badge=8`). The AX calls themselves aren't blocked by the runtime. A real user grants Accessibility to BatFlow itself in System Settings.
- The hotkey registers, and the panel opens and draws.
- Sparkle loads and verifies the signed feed and rejects a feed changed by one character. The full update works: download, EdDSA check, install over the running copy, relaunch as 1.1.0.
- The public key that `scripts/sparkle-public-key.swift` derives from the private key verified a `sign_update` signature with CryptoKit (`true`), so the CI derivation matches Sparkle's.
- The packaging commands (`hdiutil create`, `codesign` on the DMG, `ditto` zip and unzip, then verify) ran cleanly with the local identity.

Gatekeeper (`spctl`) can't be checked on this Mac: assessments are turned off here (`spctl` reports `override=security disabled`), and an Apple Development signature is never accepted by Gatekeeper anyway. The release job runs those checks on the runner with the Developer ID build and fails unless `source=Notarized Developer ID` is reported.

### CI, without secrets

The runner has Gatekeeper on (`spctl --status` → `assessments enabled`, and the ad-hoc build is `rejected`), so the release job's `spctl` checks mean something. PR #8 runs **Build (unsigned)**: the ad-hoc build, a launch smoke test, then the artifact. It passes: <https://github.com/nelitow/BatFlow/actions/runs/49151550326>. On the runner (a VM with no SMC or battery) the smoke test reports `PASS notch-panel`, `PASS hotkey` and `INFO sparkle: no SUPublicEDKey in this build, updater off`. **Sign, notarize and publish** is skipped, because it only runs on tags.

### Not run yet (needs the owner's credentials)

The tag job itself: certificate import, notarization, stapling, `spctl` and publishing. `actionlint` passes on the workflow, and each step uses the standard commands, but its first real run is the first release.

## Owner steps left

1. Create the **Developer ID Application** certificate and export `DeveloperID.p12` (RELEASING.md §1).
2. Create the **App Store Connect API key**, Developer role (§2).
3. Generate the **Sparkle keys** with `generate_keys --account batflow`, export the private key and back it up (§3).
4. Add the GitHub secrets (§4):
   `MACOS_CERTIFICATE_P12_BASE64`, `MACOS_CERTIFICATE_PASSWORD`, `APP_STORE_CONNECT_API_KEY_P8_BASE64`, `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_API_ISSUER_ID`, `SPARKLE_PRIVATE_KEY`, and optionally `HOMEBREW_TAP_TOKEN`.
5. Create `nelitow/homebrew-tap` (§5), because the README and the website show the `brew` command.
6. Merge PR #8 **right before** tagging, once steps 1 to 5 are done, then `git tag -a v1.1.0 -m "BatFlow 1.1.0" && git push origin v1.1.0`, and watch the run. Merging earlier makes the README on `main` say "signed and notarized" and show the `brew` command while the latest release is still the ad-hoc 1.0.8.
7. Copy the release's `batflow.rb` into the tap, unless `HOMEBREW_TAP_TOKEN` is set.
8. Turn on GitHub Pages for `main` `/docs` and submit the sitemap (§6).
9. On your own Mac: quit the old BatFlow, install 1.1.0, allow Accessibility for the new app, remove the old entry, and re-add it to Login Items if you want it there.

Also worth doing, but not blocking: the app has no icon yet. Sparkle's dialogs and Finder show the generic app icon.
