import CoreLocation
import MapKit

/// Looks up coordinates for projects that have none (or obviously wrong ones). Only public street addresses are sent.
enum Geocoder {
    static func coordinate(for address: String) async -> CLLocationCoordinate2D? {
        if #available(macOS 26.0, iOS 26.0, *) {
            guard let request = MKGeocodingRequest(addressString: address) else { return nil }
            return try? await request.mapItems.first?.location.coordinate
        } else {
            return try? await CLGeocoder().geocodeAddressString(address).first?.location?.coordinate
        }
    }
}
