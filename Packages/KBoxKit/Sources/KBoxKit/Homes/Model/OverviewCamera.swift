import CoreLocation
import MapKit
import SwiftUI

/// The overview camera that fits every project: north up, tilted 45°.
enum OverviewCamera {
    /// Camera distance as a multiple of the span (m), for some margin.
    static let paddingFactor = 2.1
    static let minimumDistance: CLLocationDistance = 3_000

    static func fitting(_ coordinates: [CLLocationCoordinate2D]) -> MapCamera? {
        guard let first = coordinates.first else { return nil }
        var (minLat, maxLat, minLng, maxLng) = (first.latitude, first.latitude, first.longitude, first.longitude)
        for c in coordinates.dropFirst() {
            minLat = min(minLat, c.latitude)
            maxLat = max(maxLat, c.latitude)
            minLng = min(minLng, c.longitude)
            maxLng = max(maxLng, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let metersPerDegree = 111_000.0
        let height = (maxLat - minLat) * metersPerDegree
        let width = (maxLng - minLng) * metersPerDegree * cos(center.latitude * .pi / 180)
        let distance = max(max(width, height) * paddingFactor, minimumDistance)
        return MapCamera(centerCoordinate: center, distance: distance, heading: 0, pitch: 45)
    }
}
