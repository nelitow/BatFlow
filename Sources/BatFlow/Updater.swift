import AppKit
import Combine
import Sparkle

/// Sparkle auto-updates. Only runs in builds that carry `SUPublicEDKey` (release
/// builds from CI); local and pull-request builds have no key and no updater.
@MainActor
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    @Published private(set) var canCheckForUpdates = false
    private var controller: SPUStandardUpdaterController?
    /// Feed override and result callback, only used by `--self-test`.
    var feedURLOverride: String?
    var probeHandler: ((String) -> Void)?
    var installHandler: ((String, @escaping () -> Void) -> Void)?

    var isAvailable: Bool { controller != nil }
    var updater: SPUUpdater? { controller?.updater }

    static var isConfigured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let key = (info["SUPublicEDKey"] as? String) ?? ""
        let feed = (info["SUFeedURL"] as? String) ?? ""
        return !key.isEmpty && !feed.isEmpty
    }

    func start() {
        guard controller == nil, Self.isConfigured else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        // Started by hand: the standard controller would show a modal alert on failure.
        do {
            try controller.updater.start()
        } catch {
            NSLog("BatFlow: updater failed to start: %@", String(describing: error))
            return
        }
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        // BatFlow has no Dock icon; without this Sparkle's window opens behind other apps.
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }
}

extension Updater: SPUUpdaterDelegate {
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        MainActor.assumeIsolated { feedURLOverride }
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        MainActor.assumeIsolated { finishProbe("found \(version)") }
    }

    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        let message = error.map { "error: \($0.localizedDescription)" } ?? "finished"
        MainActor.assumeIsolated { finishProbe(message) }
    }

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        return MainActor.assumeIsolated {
            guard let installHandler else { return false }
            installHandler(version, immediateInstallationBlock)
            return true
        }
    }

    func finishProbe(_ outcome: String) {
        probeHandler?(outcome)
        probeHandler = nil
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) }
    }
}
