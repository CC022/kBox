import MapKit
import SwiftUI

/// Tour: fly to each project of the current filter in turn, about 4 s at each, slowly pushing in, north up.
extension HomesStore {
    static let tourFlightSeconds = 2.5
    static let tourHoldSeconds = 4.0

    var tourProject: Project? {
        guard tour.isActive, tour.stops.indices.contains(tour.index) else { return nil }
        let id = tour.stops[tour.index]
        return projects.first { $0.id == id }
    }

    /// - onlyNew: tour just the new, unopened listings.
    func startTour(onlyNew: Bool = false) {
        let stops = tourStops(order: tour.order, onlyNew: onlyNew)
        guard !stops.isEmpty else { return }
        tour = TourState(isActive: true, isPaused: false, order: tour.order, stops: stops, index: 0)
        runTour()
    }

    func stopTour() {
        guard tour.isActive else { return }
        cancelTourTask()
        tour.isActive = false
        tour.isPaused = false
        freezeCamera()
    }

    func pauseTour(freezingCamera: Bool = true) {
        guard tour.isActive, !tour.isPaused else { return }
        cancelTourTask()
        tour.isPaused = true
        if freezingCamera {
            freezeCamera()
        }
    }

    func resumeTour() {
        guard tour.isActive, tour.isPaused else { return }
        tour.isPaused = false
        runTour()
    }

    func toggleTourPause() {
        tour.isPaused ? resumeTour() : pauseTour()
    }

    func stepTour(by offset: Int) {
        guard tour.isActive, !tour.stops.isEmpty else { return }
        cancelTourTask()
        let count = tour.stops.count
        tour.index = ((tour.index + offset) % count + count) % count
        if tour.isPaused {
            flyToCurrentStop()
        } else {
            runTour()
        }
    }

    /// A new order continues from the current stop.
    func setTourOrder(_ order: TourOrder) {
        tour.order = order
        guard tour.isActive else { return }
        let currentID = tourProject?.id
        let stopSet = Set(tour.stops)
        tour.stops = ProjectOrdering.tour(mapItems.map(\.project), order: order).map(\.id).filter(stopSet.contains)
        tour.index = currentID.flatMap { tour.stops.firstIndex(of: $0) } ?? 0
    }

    private func tourStops(order: TourOrder, onlyNew: Bool) -> [String] {
        let newIDs = self.newIDs
        let projects = mapItems.map(\.project).filter { !onlyNew || newIDs.contains($0.id) }
        return ProjectOrdering.tour(projects, order: order).map(\.id)
    }

    private func cancelTourTask() {
        tourTask?.cancel()
        tourTask = nil
    }

    private func runTour() {
        cancelTourTask()
        tourTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.playCurrentStop()
                guard !Task.isCancelled, !self.tour.stops.isEmpty else { return }
                self.tour.index = (self.tour.index + 1) % self.tour.stops.count
            }
        }
    }

    private func playCurrentStop() async {
        guard let coordinate = flyToCurrentStop() else {
            try? await Task.sleep(for: .seconds(1))
            return
        }
        try? await Task.sleep(for: .seconds(reduceMotion ? 0.5 : Self.tourFlightSeconds))
        guard !Task.isCancelled else { return }
        if !reduceMotion {
            withAnimation(.linear(duration: Self.tourHoldSeconds)) {
                position = .camera(MapCamera(centerCoordinate: coordinate, distance: 380, heading: Self.northHeading, pitch: 64))
            }
        }
        try? await Task.sleep(for: .seconds(Self.tourHoldSeconds))
    }

    @discardableResult
    private func flyToCurrentStop() -> CLLocationCoordinate2D? {
        guard let project = tourProject, let coordinate = coordinate(for: project) else { return nil }
        selectedID = project.id
        let camera = MapCamera(centerCoordinate: coordinate, distance: 480, heading: Self.northHeading, pitch: 58)
        move(to: camera, duration: Self.tourFlightSeconds)
        return coordinate
    }
}
