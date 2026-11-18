import CoreLocation

/// Which pins get an address label.
///
/// None when the camera is far out; closer in, labels are placed by priority and skipped when too near
/// one already placed, so two lots 45 m apart (Cozette Ln) don't print on top of each other.
enum LabelLayout {
    /// Labels only below this camera distance (m).
    static let maxCameraDistance: Double = 1_500

    /// Minimum gap between labels, as a fraction of the camera distance.
    static let separationRatio = 0.14

    struct Item: Sendable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let priority: Int
    }

    static func labeledIDs(for items: [Item], cameraDistance: Double, selectedID: String?) -> Set<String> {
        guard cameraDistance < maxCameraDistance else { return [] }
        let minSeparation = cameraDistance * separationRatio

        let ordered = items.sorted { a, b in
            if (a.id == selectedID) != (b.id == selectedID) { return a.id == selectedID }
            return a.priority != b.priority ? a.priority < b.priority : a.id < b.id
        }

        var placed: [CLLocation] = []
        var result: Set<String> = []
        for item in ordered {
            let location = CLLocation(latitude: item.coordinate.latitude, longitude: item.coordinate.longitude)
            if placed.allSatisfy({ $0.distance(from: location) >= minSeparation }) {
                placed.append(location)
                result.insert(item.id)
            }
        }
        return result
    }
}
