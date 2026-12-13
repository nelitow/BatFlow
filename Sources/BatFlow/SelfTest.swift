import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Sparkle

/// `--self-test [--self-test-out <file>] [--self-test-feed <url> [--self-test-update]]` exercises each
/// subsystem in the running, signed app and writes one line per check, then quits.
/// Used to show the hardened runtime needs no entitlements (see READY.md).
@MainActor
enum SelfTest {
    static var isRequested: Bool { CommandLine.arguments.contains("--self-test") }

    static func argument(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    static func run(notch: NotchController) async {
        var lines: [String] = []
        func record(_ status: String, _ name: String, _ detail: String) {
            lines.append("\(status) \(name): \(detail)")
        }

        let info = Bundle.main.infoDictionary ?? [:]
        record("INFO", "bundle", "\(Bundle.main.bundleIdentifier ?? "?") \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))")
        let migrated = LegacyDefaults.keys.map { "\($0)=\(UserDefaults.standard.object(forKey: $0).map { "\($0)" } ?? "unset")" }
        record("INFO", "defaults", migrated.joined(separator: " "))

        let service = PowerTelemetryService.shared
        let smc = ["TB0T", "TB1T", "TB2T", "PSTR", "PDTR"].map { key in
            "\(key)=\(service.readSMCFloatKey(key).map { String(format: "%.2f", $0) } ?? "nil")"
        }
        let smcOK = ["TB0T", "TB1T", "TB2T", "PSTR"].contains { service.readSMCFloatKey($0) != nil }
        record(smcOK ? "PASS" : "FAIL", "smc", smc.joined(separator: " "))

        let snap = service.fetchSnapshot()
        record(snap.batteryPercent > 0 ? "PASS" : "FAIL", "iokit-battery",
               String(format: "battery=%d%% charger=%@ in=%.1fW system=%.1fW battery=%.1fW cycles=%d",
                      snap.batteryPercent, snap.hasChargerConnected ? "yes" : "no", snap.chargerWattsActual,
                      snap.systemWatts, snap.batteryWatts, snap.cycleCount))

        let sampler = AppPowerSampler()
        _ = sampler.sample(activeWatts: 10)
        try? await Task.sleep(for: .seconds(1))
        let estimates = sampler.sample(activeWatts: 10) ?? []
        record(estimates.isEmpty ? "FAIL" : "PASS", "proc-rusage",
               "\(estimates.count) apps, top: \(estimates.prefix(3).map(\.name).joined(separator: ", "))")

        let trusted = AXIsProcessTrusted()
        let slack = SlackBadgeStore.shared
        await slack.refresh()
        record(trusted ? "PASS" : "INFO", "accessibility",
               "trusted=\(trusted) slackRunning=\(slack.isRunning) badge=\(slack.label ?? "none")")

        let hotKey = GlobalHotKey {}
        let testStatus = hotKey.register(keyCode: UInt32(kVK_F19), modifiers: UInt32(controlKey | optionKey | shiftKey))
        hotKey.unregister()
        record(testStatus == noErr ? "PASS" : "FAIL", "hotkey",
               "test combo ctrl-opt-shift-F19 status=\(testStatus), app \(GlobalHotKey.displayString) status=\(notch.hotKeyStatus.map { "\($0)" } ?? "off")")

        notch.open(pinned: true)
        try? await Task.sleep(for: .seconds(1))
        record(notch.isPanelVisible && notch.isOpen ? "PASS" : "FAIL", "notch-panel",
               "visible=\(notch.isPanelVisible) expanded=\(notch.isOpen) frame=\(notch.panelFrameDescription)")
        notch.close()

        let updater = Updater.shared
        if !Updater.isConfigured {
            record("INFO", "sparkle", "no SUPublicEDKey in this build, updater off")
        } else if !updater.isAvailable {
            record("FAIL", "sparkle", "configured but not started")
        } else if updater.feedURLOverride != nil {
            let outcome = await updater.probe()
            record(outcome.hasPrefix("found") ? "PASS" : "FAIL", "sparkle", "started, probe \(outcome)")
        } else {
            record("PASS", "sparkle", "started, canCheckForUpdates=\(updater.canCheckForUpdates)")
        }

        // Downloads, verifies and installs the update from the feed, then relaunches.
        if CommandLine.arguments.contains("--self-test-update"), let sparkle = updater.updater {
            updater.installHandler = { version, install in
                record("PASS", "sparkle-update", "downloaded and verified \(version), installing")
                write(lines)
                install()
            }
            sparkle.automaticallyChecksForUpdates = true
            sparkle.automaticallyDownloadsUpdates = true
            while sparkle.sessionInProgress { try? await Task.sleep(for: .milliseconds(200)) }
            sparkle.checkForUpdatesInBackground()
            try? await Task.sleep(for: .seconds(60))
            record("FAIL", "sparkle-update", "no update installed within 60 s")
        }

        write(lines)
        try? await Task.sleep(for: .milliseconds(500))
        NSApp.terminate(nil)
    }

    private static func write(_ lines: [String]) {
        let report = lines.joined(separator: "\n") + "\n"
        if let path = argument(after: "--self-test-out") {
            try? report.write(toFile: path, atomically: true, encoding: .utf8)
        } else {
            FileHandle.standardOutput.write(Data(report.utf8))
        }
    }
}

extension Updater {
    /// Background check with no UI: loads and verifies the (signed) feed.
    func probe() async -> String {
        guard let updater else { return "no updater" }
        return await withCheckedContinuation { continuation in
            probeHandler = { continuation.resume(returning: $0) }
            updater.checkForUpdateInformation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                self?.finishProbe("timed out")
            }
        }
    }
}
