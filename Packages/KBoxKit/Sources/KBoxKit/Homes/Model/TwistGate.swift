import Foundation
import os

/// Two-finger rotation diagnostics: `log stream --level debug --predicate 'subsystem == "kBox"'`.
let twistLog = Logger(subsystem: "kBox", category: "twist")

/// Decides when a two-finger gesture is a rotation, the way Maps does: a pinch zooms without turning,
/// and the map only starts to turn once the fingers have clearly twisted. From then on it follows the
/// fingers, measured from the angle where rotation started, so nothing jumps.
struct TwistGate {
    /// Twist needed before the map turns.
    static let engageDegrees = 15.0
    /// Twist needed once the gesture has clearly been a zoom.
    static let engageDegreesWhileZooming = 30.0
    /// Scale change (either way) that marks the gesture as a zoom.
    static let zoomScale = 1.12

    private(set) var isRotating = false
    private(set) var isZooming = false
    private var engageAngle = 0.0

    mutating func zoomChanged(scale: Double) {
        guard !isRotating, scale > 0 else { return }
        if abs(log(scale)) >= log(Self.zoomScale) {
            isZooming = true
        }
    }

    /// Degrees turned since rotation started (clockwise positive, as the gesture reports it), or nil while the
    /// gesture does not count as a rotation.
    mutating func twistChanged(degrees: Double) -> Double? {
        if !isRotating {
            let threshold = isZooming ? Self.engageDegreesWhileZooming : Self.engageDegrees
            guard abs(degrees) >= threshold else { return nil }
            isRotating = true
            engageAngle = degrees
        }
        return degrees - engageAngle
    }

    mutating func reset() {
        self = TwistGate()
    }
}
