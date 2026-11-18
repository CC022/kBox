import CoreLocation
import Foundation
import Testing
@testable import KBoxKit

/// Parsing aro.homes, on trimmed-down fragments of the two pages (the real pages are never stored).
struct AroParserTests {
    static let buyHTML = """
    <html><body><div id="vb-data" class="vb-data"><div class="w-dyn-list"><div role="list" class="w-dyn-items">
    <div role="listitem" class="w-dyn-item"><div data-vb="item"><span data-f="name">11841 Southwood Dr</span>\
    <span data-f="slug">11841-southwood</span><span data-f="address">11841 Southwood Drive, Saratoga 95070</span>\
    <span data-f="price">$3,848,000</span><span data-f="lat">37.295557</span><span data-f="lng">-121.986057</span>\
    <span data-f="sqft">2,715</span><span data-f="status"></span><span data-f="ohsath">2-5 PM</span>\
    <span data-f="ohsunh" class="w-dyn-bind-empty"></span><img src="https://example.com/a.jpg" loading="lazy" data-f="img" alt=""/></div></div>
    <div role="listitem" class="w-dyn-item"><div data-vb="item"><span data-f="name">12 Maywood Ln</span>\
    <span data-f="address">12 Maywood Lane, Menlo Park 94025</span><span data-f="price">$5,650,000</span>\
    <span data-f="lat">37.275903</span><span data-f="lng">-121.886634</span><span data-f="sqft">2715</span></div></div>
    <div role="listitem" class="w-dyn-item"><div data-vb="item"><span data-f="name">3012 Vistamont Dr</span>\
    <span data-f="address">3012 Vistamont Dr, San Jose 95118</span><span data-f="price">$2,898,000</span>\
    <span data-f="lat">37.275903</span><span data-f="lng">-121.886634</span><span data-f="sqft">2,715</span></div></div>
    <div role="listitem" class="w-dyn-item"><div data-vb="item"><span data-f="name">2076 Coastland Ave</span>\
    <span data-f="address">2076 Coastland Avenue, San Jose, Ca 95125</span><span data-f="price">$3,148,000</span>\
    <span data-f="lat">37.295481</span><span data-f="lng">-121.883636</span><span data-f="sqft">2,715</span></div></div>
    </div></div></div></body></html>
    """

    static let ourHomesHTML = """
    <div data-status="On Market" class="oh-strip-list w-dyn-list"><div role="list" class="oh-strip-items w-dyn-items">
    <a href="/buy-an-aro-home" class="oh-strip-item"><div class="oh-strip-name">11841 Southwood Dr</div>\
    <div class="oh-strip-status">Saratoga</div><div class="oh-home-slug">11841southwood</div></a></div></div>
    <div data-status="In Contract" class="oh-strip-list w-dyn-list"><a class="oh-strip-item">\
    <div class="oh-strip-name">2076 Coastland Ave</div><div class="oh-home-slug">2076-coastland-ave</div></a></div>
    <div data-status="Coming Soon" class="oh-strip-list w-dyn-list"><a class="oh-strip-item">\
    <div class="oh-strip-name">12 Maywood Ln</div><div class="oh-home-slug">12maywood</div></a></div>
    <div data-status="Sold" class="oh-strip-list w-dyn-list"><a class="oh-strip-item">\
    <div class="oh-strip-name">3012 Vistamont Dr</div><div class="oh-home-slug">3012vistamont</div></a></div>
    <div data-status="On Market" class="oh-avail-list w-dyn-list"><div class="oh-home-slug">ignored</div></div>
    """

    let homes: [AroHome]

    init() throws {
        homes = try AroParser.parse(buyHTML: Self.buyHTML, ourHomesHTML: Self.ourHomesHTML)
    }

    @Test func readsEveryListing() {
        #expect(homes.map(\.name) == ["11841 Southwood Dr", "12 Maywood Ln", "3012 Vistamont Dr", "2076 Coastland Ave"])
        #expect(homes.map(\.status) == [.onMarket, .underConstruction, .completed, .inContract])
        #expect(homes.map(\.city) == ["Saratoga", "Menlo Park", "San Jose", "San Jose"])
    }

    @Test func fieldsOfOneHome() throws {
        let home = try #require(homes.first)
        #expect(home.price == 3_848_000)
        #expect(home.sqft == 2_715)
        #expect(home.openHouse == "周六 2-5 PM")
        #expect(home.photo?.absoluteString == "https://example.com/a.jpg")
        let project = home.project
        #expect(project.id == "aro-11841southwooddr")
        #expect(project.type == .newBuild)
        #expect(project.listingURL?.absoluteString == "https://www.aro.homes/listings/11841southwood")
        #expect(project.summary.contains("2,715 尺"))
    }

    /// Menlo Park placed in San Jose, and two homes sharing one coordinate.
    @Test func badCoordinatesAreFlagged() {
        let projects = homes.map(\.project)
        let suspicious = AroParser.suspiciousIDs(projects)
        #expect(suspicious == ["aro-12maywoodln", "aro-3012vistamontdr"])
    }

    @Test(arguments: [
        ("15 Maywood Lane, Menlo Park 94025", "Menlo Park"),
        ("2076 Coastland Avenue, San Jose, Ca 95125", "San Jose"),
        ("457 Coronado Ave, Half Moon Bay 94019", "Half Moon Bay"),
    ])
    func cityFromAddress(address: String, expected: String) {
        #expect(AroParser.city(fromAddress: address) == expected)
    }

    @Test func pageWithoutListingsThrows() {
        #expect(throws: AroError.layoutChanged) {
            try AroParser.parse(buyHTML: "<html></html>", ourHomesHTML: "")
        }
    }

    @Test func bundledSnapshotLoads() throws {
        let snapshot = try #require(AroFetcher.bundledSnapshot())
        #expect(snapshot.homes.count > 30)
        #expect(Set(snapshot.homes.map(\.id)).count == snapshot.homes.count)
        #expect(snapshot.homes.allSatisfy { !$0.city.isEmpty && $0.price != nil })
        #expect(snapshot.homes.contains { $0.status == .onMarket })
    }

    @Test func aroOverviewIsWiderThanSB9() throws {
        let sb9 = try DatasetLoader.loadBundled().projects.compactMap(\.jsonCoordinate)
        let projects = try #require(AroFetcher.bundledSnapshot()).homes.map(\.project)
        let suspicious = AroParser.suspiciousIDs(projects)
        let aro = projects.filter { !suspicious.contains($0.id) }.compactMap(\.jsonCoordinate)
        let sb9Camera = try #require(OverviewCamera.fitting(sb9))
        let aroCamera = try #require(OverviewCamera.fitting(aro))
        #expect(aroCamera.distance > sb9Camera.distance)
    }
}
