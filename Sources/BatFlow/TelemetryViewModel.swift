import Foundation
import Combine
import SwiftUI

public enum TempUnit: String, CaseIterable, Identifiable, Codable {
    case celsius = "°C"
    case fahrenheit = "°F"

    public var id: String { rawValue }
}

extension Notification.Name {
    static let batFlowHotKeySettingChanged = Notification.Name("BatFlowHotKeySettingChanged")
}

@MainActor
public final class TelemetryViewModel: ObservableObject {
    @Published public private(set) var currentSnapshot: PowerSnapshot
    @Published public private(set) var history: [PowerSnapshot] = []
    /// Per-app estimates; `nil` until two samples have been taken since opening.
    @Published private(set) var appEstimates: [AppPowerEstimate]?

    /// True while the notch panel is open. The full poll (history, per-app
    /// sampling) only runs while this is set; otherwise a lighter poll feeds the
    /// readout beside the notch.
    public var isNotchVisible: Bool = false {
        didSet {
            guard isNotchVisible != oldValue else { return }
            if isNotchVisible {
                refresh()
            } else {
                appSampler.reset()
                appEstimates = nil
            }
            startTimer()
        }
    }

    @AppStorage("tempUnit") public var tempUnit: TempUnit = .celsius
    @AppStorage("pollingInterval") public var pollingInterval: Double = 2.0 {
        didSet { if isNotchVisible { startTimer() } }
    }
    @AppStorage("notchOpensOnHover") public var notchOpensOnHover: Bool = true
    @AppStorage("notchHotKeyEnabled") public var notchHotKeyEnabled: Bool = true {
        didSet { NotificationCenter.default.post(name: .batFlowHotKeySettingChanged, object: nil) }
    }
    @AppStorage("showsNotchPower") public var showsNotchPower: Bool = true {
        didSet { if !isNotchVisible { startTimer() } }
    }

    private var timerCancellable: AnyCancellable?
    private var liveCancellable: AnyCancellable?
    private var lastFreshSample: Date?
    private let service = PowerTelemetryService.shared
    private let appSampler = AppPowerSampler()
    /// Recent system-power readings, open or closed, used to find the idle floor.
    private var floorSamples: [(time: Date, watts: Double)] = []

    /// Samples kept for the sparkline (about 6 minutes at the default 2 s interval).
    private static let historyLimit = 180
    /// The SMC refreshes its power rails about once a second, so polling much
    /// faster than this finds nothing new. A full snapshot costs ~1 ms.
    private static let closedInterval: TimeInterval = 1
    /// While the panel is open, the readings are polled this often so a new SMC
    /// value is picked up within a fraction of its ~1 s cadence. The views then
    /// glide to it at the display's refresh rate (see `LiveMotion`).
    private static let liveInterval: TimeInterval = 0.25
    private static let floorWindow: TimeInterval = 30 * 60
    private static let typicalIdleWatts: Double = 5

    public init() {
        currentSnapshot = service.fetchSnapshot()
        recordFloorSample(currentSnapshot)
        startTimer()
    }

    /// The lowest system draw seen recently (display, radios, the always-on
    /// background), capped at a typical laptop idle so a freshly launched app,
    /// which has only seen busy samples, doesn't hide everything in the floor.
    /// What sits above it is what running apps are adding.
    var idleFloorWatts: Double {
        min(floorSamples.map(\.watts).min() ?? 0, Self.typicalIdleWatts)
    }

    private func startTimer() {
        timerCancellable?.cancel()
        timerCancellable = nil
        liveCancellable?.cancel()
        liveCancellable = nil
        if isNotchVisible {
            timerCancellable = Timer.publish(every: pollingInterval, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in self?.refresh() }
            liveCancellable = Timer.publish(every: Self.liveInterval, tolerance: 0.05, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in self?.refreshLive() }
        } else if showsNotchPower {
            timerCancellable = Timer.publish(every: Self.closedInterval, tolerance: 0.25, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in self?.refreshLive() }
        }
    }

    /// Picks up fresh readings without touching history or the app split.
    /// Publishes only when something shown actually changed.
    private func refreshLive() {
        let snap = service.fetchSnapshot()
        recordFloorSample(snap)
        if !snap.hasSameReadings(as: currentSnapshot) {
            publish(snap)
        }
    }

    /// Sets the snapshot and tracks how often the SMC actually produces a new
    /// system reading, so glides can last exactly one sample gap.
    private func publish(_ snap: PowerSnapshot) {
        if snap.systemWatts != currentSnapshot.systemWatts {
            let now = snap.timestamp
            if let last = lastFreshSample {
                let gap = min(max(now.timeIntervalSince(last), 0.4), 2.5)
                LiveMotion.duration += (gap - LiveMotion.duration) * 0.3
            }
            lastFreshSample = now
        }
        currentSnapshot = snap
    }

    private func refresh() {
        let snap = service.fetchSnapshot()
        publish(snap)
        recordFloorSample(snap)
        history.append(snap)
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
        let active = max(0, snap.systemWatts - idleFloorWatts)
        if let estimates = appSampler.sample(activeWatts: active) {
            appEstimates = estimates
        }
    }

    private func recordFloorSample(_ snap: PowerSnapshot) {
        guard snap.systemWatts > 0 else { return }
        let now = Date()
        // The live poll runs several times a second; one floor sample a second is plenty.
        if let last = floorSamples.last, now.timeIntervalSince(last.time) < 1 {
            if snap.systemWatts < last.watts { floorSamples[floorSamples.count - 1].watts = snap.systemWatts }
            return
        }
        floorSamples.append((now, snap.systemWatts))
        let cutoff = now.addingTimeInterval(-Self.floorWindow)
        if let first = floorSamples.first, first.time < cutoff {
            floorSamples.removeAll { $0.time < cutoff }
        }
    }
    public func formattedTemp(_ tempC: Double) -> String {
        switch tempUnit {
        case .celsius:
            return String(format: "%.1f°C", tempC)
        case .fahrenheit:
            return String(format: "%.1f°F", tempC * 9.0 / 5.0 + 32.0)
        }
    }
}
