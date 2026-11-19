import Foundation
import Testing
@testable import KBoxKit

/// The repository is public: the bundled data must not carry personal details.
struct HomesPrivacyTests {
    private func resource(_ name: String) throws -> String {
        let url = try #require(DatasetLoader.resourceURL(name))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func sb9DataHasNoPersonalDetails() throws {
        let text = try resource("sb9-projects")
        // No individual named as a contractor (companies are fine), no private purchase prices
        // ("…以 $x 购入"), e-mail addresses or phone numbers. Rules only: the test must not quote what it hides.
        #expect(text.range(of: #"承包商\s*[A-Z][a-z]+ [A-Z][a-z]+\b"#, options: .regularExpression) == nil)
        #expect(text.range(of: #"\$[\d,]+\s*购入"#, options: .regularExpression) == nil)
        #expect(text.range(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, options: .regularExpression) == nil)
        #expect(text.range(of: #"\(?\d{3}\)?[\s.-]\d{3}[.-]\d{4}"#, options: .regularExpression) == nil)
    }

    /// Only public listing fields; nothing else from the web pages.
    @Test func aroSnapshotKeepsOnlyListingFields() throws {
        let text = try resource("aro-snapshot")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(Set(json.keys) == ["fetchedAt", "homes"])
        let homes = try #require(json["homes"] as? [[String: Any]])
        let allowed: Set<String> = ["name", "city", "price", "sqft", "lat", "lng", "status", "openHouse", "photo", "slug"]
        for home in homes {
            #expect(Set(home.keys).isSubset(of: allowed))
        }
        #expect(!text.contains("<"), "no HTML")
        #expect(text.range(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, options: .regularExpression) == nil)
    }

    /// What is cached from the city permit systems: numbers, types, status, address, dates and two flags.
    @Test func permitRecordsKeepOnlyPublicFields() throws {
        let record = PermitRecord(source: .sanJose, number: "2026-000001-RS", kind: .building, typeLabel: "1 & 2 Family",
                                  rawStatus: "Active", address: "100 EXAMPLE AV", applied: .now, issued: .now, finaled: nil,
                                  splitsLot: true, buildsHomes: true)
        var cache = SB9Cache()
        cache.cities[.sanJose] = .init(fetchedAt: .now, records: [record])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let json = try #require(try JSONSerialization.jsonObject(with: encoder.encode(cache)) as? [String: Any])
        let cities = try #require(json["cities"] as? [String: Any])
        let entry = try #require(cities["San Jose"] as? [String: Any])
        let records = try #require(entry["records"] as? [[String: Any]])
        let allowed: Set<String> = ["source", "number", "kind", "typeLabel", "rawStatus", "address", "applied", "issued",
                                    "finaled", "splitsLot", "buildsHomes"]
        for record in records {
            #expect(Set(record.keys).isSubset(of: allowed))
        }
    }
}
