#if os(macOS)
import AppKit
import MapKit
import SwiftUI

/// Two-finger rotation for the Mac map, from both inputs:
///
/// - **Trackpad**: rotate / magnify events. The map view takes them itself, so SwiftUI gestures never see them;
///   a local event monitor sees every event before it is dispatched and lets it through unchanged.
/// - **Touch display** (macOS 27): direct touches produce no rotate / magnify events at all; they only reach
///   gesture recognizers (whose `allowedTouchTypes` default to `.direct`). So an `NSRotationGestureRecognizer`
///   is attached to the map view itself and recognizes alongside the map's own pinch and pan.
///
/// Whichever input starts a gesture owns it until it ends, so a trackpad twist that also reaches the recognizer
/// is not counted twice. Once `TwistGate` calls it a rotation, the map view is turned directly (no animation,
/// no SwiftUI update per step), so it stays smooth. If no map view is found it falls back to `onTwist`.
struct TwistMonitor: NSViewRepresentable {
    var isEnabled: Bool
    /// The gesture just became a rotation.
    var onRotationBegan: () -> Void
    /// Fallback: degrees twisted since the gesture began, clockwise positive.
    var onTwist: (Double) -> Void
    var onTwistEnded: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.start(watching: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attachRecognizerIfNeeded()
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSGestureRecognizerDelegate {
        private enum Source { case trackpad, touch }

        var parent: TwistMonitor
        private weak var view: NSView?
        private var monitor: Any?
        private weak var mapView: MKMapView?
        private var recognizer: NSRotationGestureRecognizer?

        /// The input that owns the gesture in progress; nil between gestures.
        private var owner: Source?
        /// Trackpad: rotate / magnify gestures still in progress (they begin and end separately).
        private var trackpadActive: Set<NSEvent.EventType> = []
        /// Trackpad: degrees twisted (clockwise positive) and scale since the gesture began.
        private var trackpadTwist = 0.0
        private var trackpadScale = 1.0
        private var gate = TwistGate()
        private var startHeading: CLLocationDirection = 0
        /// Touch: camera distance when the gesture began, to tell a pinch-zoom from a twist.
        private var startDistance: CLLocationDistance = 0

        init(parent: TwistMonitor) { self.parent = parent }

        func start(watching view: NSView) {
            self.view = view
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rotate, .magnify]) { [weak self] event in
                MainActor.assumeIsolated { self?.handleTrackpad(event) }
                return event
            }
            // The map view is in the window only after this layout pass.
            DispatchQueue.main.async { [weak self] in self?.attachRecognizerIfNeeded() }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
        }

        // MARK: Touch display

        func attachRecognizerIfNeeded() {
            guard let map = findMapView(), recognizer?.view !== map else { return }
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            let rotation = NSRotationGestureRecognizer(target: self, action: #selector(touchRotated(_:)))
            rotation.allowedTouchTypes = .direct
            rotation.delegate = self
            map.addGestureRecognizer(rotation)
            recognizer = rotation
            twistLog.debug("rotation recognizer attached to \(String(describing: type(of: map)), privacy: .public)")
        }

        /// Recognize alongside the map's own pinch and pan.
        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func touchRotated(_ recognizer: NSRotationGestureRecognizer) {
            twistLog.debug("recognizer state=\(recognizer.state.rawValue, privacy: .public) degrees=\(recognizer.rotationInDegrees, privacy: .public) owner=\(String(describing: self.owner), privacy: .public)")
            switch recognizer.state {
            case .began:
                guard owner == nil else { return }
                owner = .touch
                startDistance = mapView?.camera.centerCoordinateDistance ?? 0
                // Counterclockwise positive, like the trackpad's rotate events.
                turn(by: -recognizer.rotationInDegrees)
            case .changed:
                guard owner == .touch else { return }
                if let map = mapView, startDistance > 0, map.camera.centerCoordinateDistance > 0 {
                    gate.zoomChanged(scale: startDistance / map.camera.centerCoordinateDistance)
                }
                turn(by: -recognizer.rotationInDegrees)
            case .ended, .cancelled, .failed:
                guard owner == .touch else { return }
                endGesture()
            default:
                break
            }
        }

        // MARK: Trackpad

        private func handleTrackpad(_ event: NSEvent) {
            let ending = event.phase.contains(.ended) || event.phase.contains(.cancelled)
            twistLog.debug("trackpad event \(event.type.rawValue, privacy: .public) phase=\(event.phase.rawValue, privacy: .public) owner=\(String(describing: self.owner), privacy: .public)")
            if !trackpadActive.contains(event.type) {
                guard !ending, owner == .trackpad || (owner == nil && isOverView(event)) else { return }
                if owner == nil {
                    owner = .trackpad
                    trackpadTwist = 0
                    trackpadScale = 1
                }
                trackpadActive.insert(event.type)
            }
            switch event.type {
            case .rotate:
                // AppKit reports each step in degrees, counterclockwise positive.
                trackpadTwist -= Double(event.rotation)
                if !ending { turn(by: trackpadTwist) }
            case .magnify:
                trackpadScale *= 1 + Double(event.magnification)
                gate.zoomChanged(scale: trackpadScale)
            default:
                break
            }
            if ending {
                trackpadActive.remove(event.type)
                if trackpadActive.isEmpty { endGesture() }
            }
        }

        // MARK: Turning

        /// `degrees`: twisted since the gesture began, clockwise positive.
        private func turn(by degrees: Double) {
            guard parent.isEnabled else { return }
            guard let map = findMapView() else {
                twistLog.debug("no map view found; falling back")
                parent.onTwist(degrees)
                return
            }
            let wasRotating = gate.isRotating
            guard let turned = gate.twistChanged(degrees: degrees) else { return }
            if !wasRotating {
                startHeading = map.camera.heading
                parent.onRotationBegan()
            }
            // Fingers turning clockwise turn the map clockwise, so the top of the screen points further west.
            let camera = map.camera.copy() as! MKMapCamera
            camera.heading = startHeading - turned
            map.setCamera(camera, animated: false)
            twistLog.debug("turn \(turned, privacy: .public) -> heading \(map.camera.heading, privacy: .public)")
        }

        private func endGesture() {
            owner = nil
            trackpadActive = []
            gate.reset()
            parent.onTwistEnded()
        }

        /// The map view drawn under this view: the deepest MKMapView in the window that contains its center.
        private func findMapView() -> MKMapView? {
            if let mapView, mapView.window != nil { return mapView }
            guard let view, let content = view.window?.contentView else { return nil }
            let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            mapView = Self.mapView(in: content, containing: center)
            return mapView
        }

        private static func mapView(in view: NSView, containing point: NSPoint) -> MKMapView? {
            if let map = view as? MKMapView, map.convert(map.bounds, to: nil).contains(point) {
                return map
            }
            for subview in view.subviews {
                if let found = mapView(in: subview, containing: point) { return found }
            }
            return nil
        }

        /// Compared on screen: an event without a window carries its location in screen coordinates.
        private func isOverView(_ event: NSEvent) -> Bool {
            guard let view, let window = view.window else { return false }
            if let eventWindow = event.window, eventWindow !== window { return false }
            let point = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) } ?? event.locationInWindow
            return window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }
    }
}
#endif
