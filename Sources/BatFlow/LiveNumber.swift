import SwiftUI

/// How readings move between samples. Each glide is linear and lasts as long
/// as the gap between samples, so a number arrives at its target right as the
/// next sample lands and the digits never sit still or lurch: the readout runs
/// one sample behind the sensor in exchange for continuous motion.
@MainActor
enum LiveMotion {
    /// The measured time between fresh SMC readings (about 1 s), kept current
    /// by `TelemetryViewModel`.
    static var duration: Double = 1.0

    static var animation: Animation { .linear(duration: duration) }

    static func quantize(_ value: Double, to resolution: Double) -> Double {
        (value / resolution).rounded() * resolution
    }
}

/// A number that interpolates to each new value, re-rendering on every display
/// frame (60 or 120 Hz) while it moves instead of jumping once per sample.
///
/// The target is snapped to `resolution` (the precision the text shows) first,
/// so sensor noise below what's visible doesn't start a glide that would redraw
/// identical text every frame.
struct LiveNumber: View {
    let value: Double
    let resolution: Double
    let format: (Double) -> String

    init(_ value: Double, resolution: Double = 0.1, format: @escaping (Double) -> String) {
        self.value = value
        self.resolution = resolution
        self.format = format
    }

    var body: some View {
        let target = LiveMotion.quantize(value, to: resolution)
        AnimatedNumberText(value: target, format: format)
            .animation(LiveMotion.animation, value: target)
    }
}

/// SwiftUI drives `animatableData` once per frame during an animation and
/// recomputes `body` each time, so the text reflects every in-between value.
private struct AnimatedNumberText: View, Animatable {
    var value: Double
    let format: (Double) -> String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(value))
    }
}
