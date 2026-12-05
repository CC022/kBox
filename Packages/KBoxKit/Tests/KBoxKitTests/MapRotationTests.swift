import Testing
@testable import KBoxKit

@MainActor
struct MapRotationTests {
    @Test(arguments: [(0.0, true), (0.5, true), (359.6, true), (-0.5, true), (720.0, true), (90.0, false), (180.0, false), (2.0, false)])
    func northUp(heading: Double, expected: Bool) {
        #expect(HomesStore.isNorthUp(heading) == expected)
    }

    @Test func onlyThe3DStylesRotate() {
        #expect(MapStyleOption.standard3D.allowsRotation)
        #expect(MapStyleOption.hybrid3D.allowsRotation)
        #expect(!MapStyleOption.flat.allowsRotation)
    }
}

struct TwistGateTests {
    @Test func smallTwistDoesNotTurn() {
        var gate = TwistGate()
        #expect(gate.twistChanged(degrees: 8) == nil)
        #expect(gate.twistChanged(degrees: -10) == nil)
        #expect(!gate.isRotating)
    }

    @Test func clearTwistTurnsWithoutJumping() {
        var gate = TwistGate()
        #expect(gate.twistChanged(degrees: 16) == 0)
        #expect(gate.twistChanged(degrees: 40) == 24)
        // Once rotating it follows the fingers back past the threshold.
        #expect(gate.twistChanged(degrees: 6) == -10)
    }

    @Test func zoomingNeedsABiggerTwist() {
        var gate = TwistGate()
        gate.zoomChanged(scale: 1.5)
        #expect(gate.isZooming)
        #expect(gate.twistChanged(degrees: 20) == nil)
        #expect(gate.twistChanged(degrees: 31) == 0)
    }

    @Test func slightScaleIsNotAZoom() {
        var gate = TwistGate()
        gate.zoomChanged(scale: 1.05)
        #expect(!gate.isZooming)
        #expect(gate.twistChanged(degrees: 16) == 0)
    }

    @Test func resetStartsOver() {
        var gate = TwistGate()
        gate.zoomChanged(scale: 0.5)
        _ = gate.twistChanged(degrees: 40)
        gate.reset()
        #expect(!gate.isRotating && !gate.isZooming)
        #expect(gate.twistChanged(degrees: 10) == nil)
    }
}
