<div align="center">

# ⚡️ BatFlow

### Next-Generation Power Flow Telemetry & Battery Monitor for macOS

[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-blue.svg?style=flat-square&logo=apple)](https://www.apple.com/macos)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange.svg?style=flat-square&logo=swift)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)
[![Release](https://img.shields.io/github/v/release/nelitow/BatFlow?include_prereleases&label=download&style=flat-square)](https://github.com/nelitow/BatFlow/releases/latest)

<br/>

## [⬇️ Download BatFlow for macOS](https://github.com/nelitow/BatFlow/releases/latest/download/BatFlow-macOS.zip)

> **Download · Unzip · Double-click to run.** No installer needed.
> Requires macOS 14 (Sonoma) or later on an Apple Silicon Mac. From 1.1.0, builds are signed with Developer ID and notarized by Apple. Builds up to 1.0.8 are unsigned: the first time, right-click BatFlow and choose **Open**.

<br/>

<img src="docs/screenshot.png" alt="BatFlow's notch panel with the Power and Apps cards" width="840" />

</div>

---

## 💡 Overview

**BatFlow** is an open-source, lightweight native macOS notch utility. Point at the notch (or press ⌃⌥N) and a panel drops down with live power telemetry, an estimate of which apps are using that power, and Slack unreads. A tiny live wattage readout sits permanently to the left of the notch.

Built with Swift, SwiftUI, and low-level IOKit & Apple SMC interfaces, BatFlow provides a real-time power breakdown, Apple Silicon SMC battery temperature sensing and USB-C accessory wattage.

> [!NOTE]
> **Read-only by design**
> Recent macOS releases include native battery charge management (such as the 80% charging limit). **BatFlow only observes**: real-time power breakdown, USB-C accessory wattage, SMC thermal monitoring and charge ETA, without interfering with macOS's own power management.

---

## ✨ Features

- 🏝 **Notch Panel** — Point at the notch (or press ⌃⌥N) to drop down a panel with two cards: Power and Apps. On Macs without a notch it opens from the top centre of the menu bar. Settings live behind the gear in the panel
- ⚡️ **Power** — Battery level, charge/drain ETA, and live watts for the adapter, system, battery and USB-C accessories, with a rolling power graph
- 🌡 **Precision SMC Battery Temperature** — Reads Apple Silicon SMC keys (`TB0T`, `TB1T`, `TB2T`) for exact temperature in °C or °F
- 🔋 **Notch Power Readout** — Power in, system draw and battery % to the left of the notch, always visible (can be turned off in Settings)
- 📊 **Power by App** — A rough estimate of each app's share of system power, from the CPU time its processes use. Helper processes count toward their app
- 💬 **Slack Unreads** — Slack's Dock badge (mentions and DMs, or • for other unreads) in the notch header. Needs Accessibility access, no Slack token
- 🔄 **Automatic Updates** — Signed updates through [Sparkle](https://sparkle-project.org) from GitHub Releases, plus **Check for Updates…** in Settings. The update check is the only network request BatFlow makes
- 🍃 **Native & Lightweight** — Swift & SwiftUI with a single dependency, Sparkle, for updates. While the panel is closed, only the notch readout updates, once a second

---

## 📦 Installation

### Option A — Direct Download (Recommended)

1. **[⬇️ Download BatFlow-macOS.zip](https://github.com/nelitow/BatFlow/releases/latest/download/BatFlow-macOS.zip)** (a `.dmg` is also attached to [each release](https://github.com/nelitow/BatFlow/releases/latest))
2. Unzip the file
3. Drag `BatFlow.app` to your **Applications** folder
4. Double-click to launch, then point at the notch or press ⌃⌥N. Open BatFlow again from Finder or Spotlight to show the panel

### Option B — Homebrew (from 1.1.0)

The cask is published with the first signed release, 1.1.0. After that:

```bash
brew install --cask nelitow/tap/batflow
```

### Option C — Build from Source

Requirements: an Apple Silicon Mac on macOS 14.0+, Xcode 15+ / Command Line Tools.

```bash
git clone https://github.com/nelitow/BatFlow.git
cd BatFlow
./scripts/build-app.sh
open build/BatFlow.app
```

Local builds are ad-hoc signed and have updates turned off. `SIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh` signs with your own identity and the hardened runtime.

### Upgrading from 1.0.8 or earlier

From 1.1.0 BatFlow has its own bundle ID, `com.nelitojr.BatFlow` (it was `com.antigravity.BatFlow`). Your settings carry over on first launch, but macOS sees a new app:

- **Accessibility:** allow it again for the Slack badge (Settings → Allow). You can remove the old BatFlow entry in **System Settings → Privacy & Security → Accessibility**.
- **Login Items:** add BatFlow again if you had it there.

Versions up to 1.0.8 can't update themselves, so download 1.1.0 once by hand; later versions update through Sparkle.

---

## 🛠 Architecture

| Layer | Detail |
|---|---|
| **Battery State** | `AppleSmartBattery` IOKit — level %, voltage, amperage, charger wattage, port output, cycle count, health |
| **Temperature** | `AppleSMC` — float keys `TB0T` / `TB1T` / `TB2T` averaged for precision |
| **System Power** | SMC key `PSTR` for real-time CPU/board power draw |
| **UI** | Borderless notch panel (AppKit) hosting SwiftUI + Swift Charts |
| **Apps** | `proc_pid_rusage` CPU time per process, grouped by enclosing `.app`, used to split system power |
| **Slack** | Slack's Dock badge via the Dock's accessibility tree |
| **Updates** | [Sparkle 2](https://sparkle-project.org) with an EdDSA-signed appcast attached to each GitHub release |
| **Release CI** | GitHub Actions — signs with Developer ID, notarizes and publishes on each `v*` tag |

---

## 🚀 CI/CD

Pull requests and pushes to `main` build an unsigned app, run a launch smoke test and upload it as a workflow artifact. Nothing is published.

Pushing a tag `vX.Y.Z` releases that version: the app is built with the version from the tag, signed with Developer ID and the hardened runtime, notarized and stapled, packaged as `BatFlow-macOS.zip` and `BatFlow-macOS.dmg`, checked with Gatekeeper, and published with a signed Sparkle appcast. If a signing secret is missing the run fails before anything is published. See [RELEASING.md](RELEASING.md).

---

## 📄 License

BatFlow is open-source under the [MIT License](LICENSE).

---

<div align="center">
Made with ❤️ for macOS · <a href="https://nelitow.github.io/BatFlow">Website</a> · <a href="https://github.com/nelitow/BatFlow/releases">Releases</a>
</div>
