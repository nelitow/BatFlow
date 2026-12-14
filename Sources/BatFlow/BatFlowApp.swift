import SwiftUI
import AppKit

@main
struct BatFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notchController: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Before anything reads settings.
        LegacyDefaults.migrateIfNeeded()

        if SelfTest.isRequested {
            Updater.shared.feedURLOverride = SelfTest.argument(after: "--self-test-feed")
        }
        Updater.shared.start()

        let notch = NotchController(viewModel: TelemetryViewModel())
        notch.start()
        notchController = notch

        if SelfTest.isRequested {
            Task { await SelfTest.run(notch: notch) }
            return
        }

        // Opens the panel (or its settings) pinned at launch, for screenshots and UI review.
        let showSettings = CommandLine.arguments.contains("--open-settings")
        if showSettings || CommandLine.arguments.contains("--open-notch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                notch.open(pinned: true)
                if showSettings { notch.showSettings() }
            }
        }
    }

    /// With no menu-bar item, opening BatFlow again (Finder, Spotlight, Dock) is the
    /// way back in if hover and the shortcut are both unavailable.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notchController?.open(makeKey: true)
        return false
    }
}
