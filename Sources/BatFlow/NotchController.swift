import AppKit
import QuartzCore
import SwiftUI
import Combine

// MARK: - Geometry

struct NotchGeometry: Equatable {
    /// Notch (or notch stand-in) rect in global screen coordinates.
    let notchRect: NSRect
    let screenFrame: NSRect
    let hasNotch: Bool

    static func current() -> NotchGeometry? {
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        guard let screen = notched ?? NSScreen.screens.first else { return nil }
        let frame = screen.frame

        if notched != nil,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = frame.width - left.width - right.width
            let height = screen.safeAreaInsets.top
            let rect = NSRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height)
            return NotchGeometry(notchRect: rect, screenFrame: frame, hasNotch: true)
        }

        // No notch: the panel grows out of the menu bar's top-centre instead.
        let menuBarHeight = max(frame.maxY - screen.visibleFrame.maxY, 24)
        let width: CGFloat = 200
        let rect = NSRect(x: frame.midX - width / 2, y: frame.maxY - menuBarHeight, width: width, height: menuBarHeight)
        return NotchGeometry(notchRect: rect, screenFrame: frame, hasNotch: false)
    }
}

// MARK: - Shared UI state

@MainActor
final class NotchState: ObservableObject {
    @Published var isExpanded = false
    @Published var showingSettings = false
    @Published var closedSize: CGSize = .zero
    @Published var openSize: CGSize = .zero
    var hasNotch = true

    static let earRadius: CGFloat = 12
    static let openContentHeight: CGFloat = 318
    static let openWidth: CGFloat = 640
}

// MARK: - Windows

/// Borderless panel that can take keyboard focus (for the New Reminder field)
/// without activating the app or stealing the menu bar.
final class NotchPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Plain AppKit view with a tracking area. Deliberately no SwiftUI so the idle
/// trigger costs nothing.
final class HoverTrackingView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var fillColor: NSColor = .clear

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func draw(_ dirtyRect: NSRect) {
        // Fully transparent pixels let the mouse fall through to windows below,
        // which would starve the tracking area. Paint an imperceptible fill.
        fillColor.setFill()
        dirtyRect.fill()
    }

    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}

/// The always-on wattage readout. It widens the notch to the left, drawn in plain
/// AppKit so that refreshing it costs next to nothing. When a new sample lands,
/// the wattages glide to it on a display link (60/120 Hz) and the link stops
/// as soon as they arrive, so an idle readout does no per-frame work.
final class PowerPillView: NSView {
    /// Space between the pill's rounded left end and the text.
    static let leadingPadding: CGFloat = 12
    /// Three stacked lines have to fit in the notch's ~32 pt height.
    static let lineHeight: CGFloat = 9.5
    /// How far the pill tucks under the hardware notch, so its flat bottom edge
    /// meets the notch's rounded corner without a gap.
    static let overlap: CGFloat = 12
    /// Gap between the text and the part of the pill hidden under the notch.
    static let textTrailingInset: CGFloat = 2

    /// Called with the width the pill needs whenever the text is redrawn.
    var onWidthChange: ((CGFloat) -> Void)?

    private var snapshot: PowerSnapshot?
    /// Adapter and system watts as currently drawn, mid-glide or settled.
    private var shown = (charger: 0.0, system: 0.0)
    private var glideFrom = (charger: 0.0, system: 0.0)
    private var glideStart: CFTimeInterval = 0
    private var glideDuration: CFTimeInterval = 1
    private var displayLink: CADisplayLink?
    /// The formatted values last drawn; the text is rebuilt only when this changes.
    private var renderedKey: [String] = []
    private var renderedWidth: CGFloat = 0
    /// Drawn straight into the view rather than through an NSTextField: during a
    /// glide the text can change dozens of times a second, and skipping the text
    /// field's Auto Layout pass keeps each change to a plain redraw.
    private var text: NSAttributedString?
    private var textSize: CGSize = .zero
    private var symbolCache: [String: NSImage] = [:]


    /// Power in (adapter, when plugged in), system draw and battery level.
    func update(_ snap: PowerSnapshot) {
        let isFirst = snapshot == nil
        snapshot = snap
        // Glide only when the readout would actually show a different number:
        // the SMC's sub-0.1 W jitter would otherwise keep the link running.
        let target = (
            LiveMotion.quantize(snap.chargerWattsActual, to: 0.1),
            LiveMotion.quantize(snap.systemWatts, to: 0.1)
        )
        let visible = (
            LiveMotion.quantize(shown.charger, to: 0.1),
            LiveMotion.quantize(shown.system, to: 0.1)
        )
        if isFirst || (displayLink == nil && visible == target) {
            shown = (snap.chargerWattsActual, snap.systemWatts)
        } else if shown != (snap.chargerWattsActual, snap.systemWatts) {
            glideFrom = shown
            glideStart = CACurrentMediaTime()
            glideDuration = LiveMotion.duration
            if displayLink == nil, window != nil {
                let link = displayLink(target: self, selector: #selector(step(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            if displayLink == nil { shown = (snap.chargerWattsActual, snap.systemWatts) }
        }
        render(forceReport: true)
    }

    func stopAnimating() {
        displayLink?.invalidate()
        displayLink = nil
        if let snap = snapshot { shown = (snap.chargerWattsActual, snap.systemWatts) }
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let snap = snapshot else { return stopAnimating() }
        let t = min(1, (link.targetTimestamp - glideStart) / glideDuration)
        shown = (
            glideFrom.charger + (snap.chargerWattsActual - glideFrom.charger) * t,
            glideFrom.system + (snap.systemWatts - glideFrom.system) * t
        )
        if t >= 1 { stopAnimating() }
        render(forceReport: false)
    }

    /// Rebuilds the text from `snapshot` and `shown`. Skips the redraw and the
    /// width report when the formatted text is unchanged (most frames: a glide
    /// crosses a 0.1 W step only every few frames).
    private func render(forceReport: Bool) {
        guard let snap = snapshot else { return }
        let chargerText = String(format: "%.1fW", shown.charger)
        let systemText = String(format: "%.1fW", shown.system)
        let key = [
            snap.hasChargerConnected ? chargerText : "",
            systemText,
            "\(snap.batteryPercent)",
            "\(snap.isCharging)"
        ]
        let changed = key != renderedKey
        guard changed || forceReport else { return }
        if changed {
            let text = makeText(snap, chargerText: chargerText, systemText: systemText)
            let bounds = text.boundingRect(with: .zero, options: [.usesLineFragmentOrigin])
            self.text = text
            textSize = CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
            renderedKey = key
            renderedWidth = textSize.width + Self.overlap + Self.textTrailingInset + Self.leadingPadding
            needsDisplay = true
            toolTip = snap.hasChargerConnected
                ? "Power in · System draw · Battery"
                : "System draw · Battery"
        }
        onWidthChange?(renderedWidth)
    }

    private func makeText(_ snap: PowerSnapshot, chargerText: String, systemText: String) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .semibold)
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 6.5, weight: .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        paragraph.minimumLineHeight = Self.lineHeight
        paragraph.maximumLineHeight = Self.lineHeight

        func append(symbol: String, _ value: String, color: NSColor) {
            if text.length > 0 {
                text.append(NSAttributedString(string: "\n", attributes: [.font: font]))
            }
            if let image = symbolImage(symbol, color: color, config: symbolConfig) {
                let attachment = NSTextAttachment()
                attachment.image = image
                text.append(NSAttributedString(attachment: attachment))
                text.append(NSAttributedString(string: " ", attributes: [.font: font]))
            }
            text.append(NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color]))
        }

        if snap.hasChargerConnected {
            append(symbol: "powerplug.fill", chargerText, color: .systemGreen)
        }
        append(symbol: "bolt.fill", systemText, color: .white)
        append(
            symbol: BatteryGlyph.name(percent: snap.batteryPercent, charging: snap.isCharging),
            "\(snap.batteryPercent)%",
            color: snap.isCharging ? .systemGreen : .white
        )

        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        return text
    }

    private func symbolImage(_ name: String, color: NSColor, config: NSImage.SymbolConfiguration) -> NSImage? {
        let key = "\(name)|\(color)"
        if let cached = symbolCache[key] { return cached }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config.applying(.init(paletteColors: [color])))
        symbolCache[key] = image
        return image
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = 8
        let path = NSBezierPath()
        path.move(to: NSPoint(x: bounds.minX, y: bounds.maxY))
        path.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY))
        path.line(to: NSPoint(x: bounds.maxX, y: bounds.minY))
        path.line(to: NSPoint(x: bounds.minX + radius, y: bounds.minY))
        path.appendArc(
            withCenter: NSPoint(x: bounds.minX + radius, y: bounds.minY + radius),
            radius: radius, startAngle: 270, endAngle: 180, clockwise: true
        )
        path.close()
        NSColor.black.setFill()
        path.fill()

        text?.draw(
            with: NSRect(
                x: bounds.maxX - Self.overlap - Self.textTrailingInset - textSize.width,
                y: (bounds.height - textSize.height) / 2,
                width: textSize.width,
                height: textSize.height
            ),
            options: [.usesLineFragmentOrigin]
        )
    }
}

/// The panel never activates the app, so every click is a "first" click. Without
/// this, buttons would need two clicks whenever another app is frontmost.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Controller

@MainActor
final class NotchController: NSObject, NSWindowDelegate {
    private let viewModel: TelemetryViewModel

    private let state = NotchState()
    private var geometry: NotchGeometry?
    private var triggerWindow: NSWindow?
    private var pillWindow: NSWindow?
    private var pillView: PowerPillView?
    private var pillWidth: CGFloat = 0
    private var panel: NotchPanel?
    private var hostingView: FirstMouseHostingView<NotchRootView>?
    private var hotKey: GlobalHotKey?
    private var cancellables = Set<AnyCancellable>()

    private var pendingOpen: DispatchWorkItem?
    private var pendingClose: DispatchWorkItem?
    private var pendingTeardown: DispatchWorkItem?
    private var isMouseInside = false
    private var isMenuTracking = false
    /// Debug/screenshot mode: ignore mouse-exit and focus-loss.
    private var isPinned = false

    private static let shadowPadding: CGFloat = 28
    /// How long the panel lingers after the pointer leaves it.
    private static let hoverCloseDelay: TimeInterval = 1.5

    var isOpen: Bool { state.isExpanded }
    var isPanelVisible: Bool { panel?.isVisible ?? false }
    var panelFrameDescription: String { panel.map { NSStringFromRect($0.frame) } ?? "none" }
    var hotKeyStatus: OSStatus? { hotKey?.status }

    init(viewModel: TelemetryViewModel) {
        self.viewModel = viewModel
        super.init()
    }

    func start() {
        rebuildForCurrentScreen()

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuildForCurrentScreen() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .batFlowHotKeySettingChanged)
            .sink { [weak self] _ in self?.updateHotKey() }
            .store(in: &cancellables)

        // A list-picker menu takes the mouse outside the panel; don't treat that as leaving.
        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in self?.isMenuTracking = true }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.isMenuTracking = false
                if !self.isMouseInside { self.scheduleClose(after: 0.4) }
            }
            .store(in: &cancellables)

        viewModel.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.updateTriggerVisibility()
                self?.updatePill()
            }
            .store(in: &cancellables)

        updateHotKey()
    }

    // MARK: Public actions

    func toggleFromHotKey() {
        if state.isExpanded {
            close()
        } else {
            open(makeKey: true)
        }
    }

    func open(makeKey: Bool = false, pinned: Bool = false) {
        guard let geometry else { return }
        pendingOpen?.cancel()
        pendingClose?.cancel()
        pendingTeardown?.cancel()
        isPinned = pinned

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrame(panelFrame(for: geometry), display: false)

        if hostingView == nil {
            let root = NotchRootView(
                state: state,
                viewModel: viewModel,
                onToggleSettings: { [weak self] in
                    guard let self else { return }
                    // Controls in a non-key panel draw in their grey inactive style.
                    self.panel?.makeKey()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        self.state.showingSettings.toggle()
                    }
                },
                onDismiss: { [weak self] in self?.close() }
            )
            let host = FirstMouseHostingView(rootView: root)
            host.frame = panel.contentView?.bounds ?? .zero
            host.autoresizingMask = [.width, .height]
            panel.contentView?.addSubview(host)
            hostingView = host
        }

        viewModel.isNotchVisible = true
        updatePill()
        if makeKey {
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }

        // Expand on the next turn so SwiftUI animates from the closed notch size.
        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
                self?.state.isExpanded = true
            }
        }

        // Tracking areas only report entry on movement. If the pointer slid off the
        // notch before the panel appeared, nothing would ever close it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.state.isExpanded, let geometry = self.geometry else { return }
            let shape = NSRect(
                x: geometry.notchRect.midX - NotchState.openWidth / 2,
                y: geometry.screenFrame.maxY - self.state.openSize.height,
                width: NotchState.openWidth,
                height: self.state.openSize.height
            )
            self.isMouseInside = shape.contains(NSEvent.mouseLocation)
            if !self.isMouseInside && !(self.panel?.isKeyWindow ?? false) {
                self.scheduleClose(after: Self.hoverCloseDelay)
            }
        }
    }

    func showSettings() {
        state.showingSettings = true
    }

    func close() {
        pendingOpen?.cancel()
        pendingClose?.cancel()
        guard state.isExpanded || panel?.isVisible == true else { return }
        isPinned = false

        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            state.isExpanded = false
        }

        let teardown = DispatchWorkItem { [weak self] in
            guard let self, !self.state.isExpanded else { return }
            self.panel?.orderOut(nil)
            // Drop the SwiftUI tree so nothing keeps rendering while closed.
            self.hostingView?.removeFromSuperview()
            self.hostingView = nil
            self.state.showingSettings = false
            self.viewModel.isNotchVisible = false
            self.updatePill()
        }
        pendingTeardown = teardown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: teardown)
    }

    // MARK: Private

    private func updateHotKey() {
        if viewModel.notchHotKeyEnabled {
            if hotKey == nil {
                hotKey = GlobalHotKey { [weak self] in self?.toggleFromHotKey() }
            }
            hotKey?.register()
        } else {
            hotKey?.unregister()
        }
    }

    private func updateTriggerVisibility() {
        guard let triggerWindow else { return }
        let shouldShow = viewModel.notchOpensOnHover
        if shouldShow && !triggerWindow.isVisible {
            triggerWindow.orderFrontRegardless()
        } else if !shouldShow && triggerWindow.isVisible {
            triggerWindow.orderOut(nil)
        }
    }

    private func rebuildForCurrentScreen() {
        let newGeometry = NotchGeometry.current()
        guard newGeometry != geometry else { return }
        close()
        geometry = newGeometry
        guard let geometry = newGeometry else { return }

        state.hasNotch = geometry.hasNotch
        state.closedSize = CGSize(
            width: geometry.notchRect.width + NotchState.earRadius * 2,
            height: geometry.notchRect.height
        )
        state.openSize = CGSize(
            width: NotchState.openWidth,
            height: geometry.notchRect.height + NotchState.openContentHeight
        )

        // Over a real notch the trigger covers dead pixels. Without one, keep it a
        // thin strip at the very top edge so it doesn't eat menu-bar clicks.
        var triggerRect = geometry.notchRect
        if !geometry.hasNotch {
            triggerRect = NSRect(x: geometry.notchRect.midX - 90, y: geometry.screenFrame.maxY - 3, width: 180, height: 3)
        }

        let trigger = triggerWindow ?? makeTriggerWindow()
        trigger.setFrame(triggerRect, display: true)
        triggerWindow = trigger
        updateTriggerVisibility()

        pillWindow = pillWindow ?? makePillWindow()
        pillWidth = 0
        updatePill()
    }

    /// Shown only beside a real notch: on other screens it would be a black blob
    /// in the middle of the menu bar. Hidden while the panel covers it anyway.
    private func updatePill() {
        guard let pillWindow, let pillView else { return }
        let shouldShow = viewModel.showsNotchPower && (geometry?.hasNotch ?? false) && !viewModel.isNotchVisible
        if shouldShow {
            if !pillWindow.isVisible { pillWindow.orderFrontRegardless() }
            pillView.update(viewModel.currentSnapshot)
        } else if pillWindow.isVisible {
            pillView.stopAnimating()
            pillWindow.orderOut(nil)
        }
    }

    private func resizePill(to width: CGFloat) {
        guard let pillWindow, let notch = geometry?.notchRect else { return }
        // Resize only when the text grows or shrinks noticeably, so the pill
        // doesn't jitter as digits change.
        guard abs(width - pillWidth) > 4 else { return }
        pillWidth = width
        pillWindow.setFrame(NSRect(
            x: notch.minX - width + PowerPillView.overlap,
            y: notch.minY,
            width: width,
            height: notch.height
        ), display: true)
    }

    private func makePillWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = Self.windowLevel
        window.collectionBehavior = Self.collectionBehavior
        window.isReleasedWhenClosed = false
        let view = PowerPillView()
        view.onWidthChange = { [weak self] width in self?.resizePill(to: width) }
        window.contentView = view
        pillView = view
        return window
    }

    private func panelFrame(for geometry: NotchGeometry) -> NSRect {
        let pad = Self.shadowPadding
        let width = NotchState.openWidth + pad * 2
        let height = state.openSize.height + pad
        return NSRect(
            x: geometry.notchRect.midX - width / 2,
            y: geometry.screenFrame.maxY - height,
            width: width,
            height: height
        )
    }

    private static let windowLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    private static let collectionBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle
    ]

    private func makeTriggerWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.level = Self.windowLevel
        window.collectionBehavior = Self.collectionBehavior
        window.isReleasedWhenClosed = false

        let view = HoverTrackingView()
        view.fillColor = NSColor.black.withAlphaComponent(0.01)
        view.onEnter = { [weak self] in self?.triggerEntered() }
        view.onExit = { [weak self] in self?.pendingOpen?.cancel() }
        window.contentView = view
        return window
    }

    private func makePanel() -> NotchPanel {
        let panel = NotchPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // SwiftUI draws a shadow that follows the notch shape.
        panel.level = Self.windowLevel
        panel.collectionBehavior = Self.collectionBehavior
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }

        let tracker = HoverTrackingView()
        tracker.onEnter = { [weak self] in
            self?.isMouseInside = true
            self?.pendingClose?.cancel()
        }
        tracker.onExit = { [weak self] in
            self?.isMouseInside = false
            self?.scheduleClose(after: Self.hoverCloseDelay)
        }
        panel.contentView = tracker
        return panel
    }

    private func triggerEntered() {
        guard viewModel.notchOpensOnHover, !state.isExpanded else {
            pendingClose?.cancel()
            return
        }
        pendingOpen?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.open() }
        pendingOpen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scheduleClose(after delay: TimeInterval) {
        guard state.isExpanded, !isPinned, !isMenuTracking, !isEditingText else { return }
        pendingClose?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isMouseInside, !self.isMenuTracking, !self.isEditingText else { return }
            self.close()
        }
        pendingClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// While the user is typing a reminder, leaving the panel must not throw it away.
    private var isEditingText: Bool {
        guard let panel, panel.isKeyWindow else { return false }
        return panel.firstResponder is NSText
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        guard !isPinned, !isMouseInside, !isMenuTracking else { return }
        close()
    }
}
