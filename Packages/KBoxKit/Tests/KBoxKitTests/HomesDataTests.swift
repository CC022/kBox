import CoreLocation
import Foundation
import Testing
@testable import KBoxKit

/// The bundled SB9 data set: parsing, optional fields, errors.
struct HomesDatasetTests {
    let dataset: Dataset

    init() throws {
        dataset = try DatasetLoader.loadBundled()
    }

    @Test func parsesAllProjects() {
        #expect(dataset.projects.count == 51)
        #expect(dataset.asOf == "2026-10-25")
        #expect(Set(dataset.projects.map(\.id)).count == 51)
    }

    @Test func everyStatusAndTypeInTheDataHasAChineseName() {
        for status in Set(dataset.projects.map(\.status)) {
            #expect(dataset.legend.status[status.rawValue] != nil)
        }
        for type in Set(dataset.projects.map(\.type)) {
            #expect(dataset.legend.type[type.rawValue] != nil)
        }
        #expect(dataset.name(for: .onMarket) == "在售")
    }

    @Test func statusAndTypeCounts() {
        let byStatus = Dictionary(grouping: dataset.projects, by: \.status).mapValues(\.count)
        #expect(byStatus == [.inReview: 22, .approved: 16, .underConstruction: 8, .completed: 3, .onMarket: 2])
        let byType = Dictionary(grouping: dataset.projects, by: \.type).mapValues(\.count)
        #expect(byType == [.splitBuild: 21, .split: 16, .splitOnly: 10, .twoUnit: 4])
    }

    @Test func optionalFieldsAreHandled() throws {
        let eden = try #require(dataset.projects.first { $0.id == "sj-eden" })
        #expect(eden.jsonCoordinate == nil)
        #expect(eden.redfin == nil)
        #expect(eden.geocodingQuery == "1268 Eden Ave, San Jose, CA")
        #expect(dataset.projects.filter { $0.price != nil }.count == 2)
        #expect(dataset.projects.filter { $0.caution != nil }.count == 1)
        #expect(dataset.projects.filter { !$0.extraLinks.isEmpty }.count == 3)
        #expect(dataset.projects.filter { $0.jsonCoordinate != nil }.count == 50)
    }

    @Test func price() throws {
        let sanRamon = try #require(dataset.projects.first { $0.id == "mv-san-ramon" })
        #expect(sanRamon.price?.usdText == "$2,688,000")
        #expect(sanRamon.priceTitle == "在售价格")
    }

    @Test func blankOptionalStringsBecomeNil() throws {
        let json = """
        {"asOf":"2026-01-01","legend":{"status":{},"type":{}},"projects":[
          {"id":"a","address":"1 A St","city":"Cupertino","lat":null,"lng":null,
           "status":"approved","type":"split","developer":"  ","records":[],"summary":"",
           "redfin":"","caution":""}
        ]}
        """
        let project = try #require(try DatasetLoader.decode(Data(json.utf8)).projects.first)
        #expect(project.developer == nil)
        #expect(project.redfin == nil)
        #expect(project.caution == nil)
    }

    @Test func unknownStatusGivesReadableError() {
        let json = """
        {"asOf":"2026-01-01","legend":{"status":{},"type":{}},"projects":[
          {"id":"a","address":"1 A St","city":"Cupertino","status":"sold","type":"split"}
        ]}
        """
        #expect {
            try DatasetLoader.decode(Data(json.utf8))
        } throws: { error in
            guard case .invalid(let message) = error as? DatasetError else { return false }
            return message.contains("projects[0].status")
        }
    }
}

struct HomesFilterTests {
    let projects: [Project]
    let cities: [String]

    init() throws {
        projects = try DatasetLoader.loadBundled().projects
        cities = ProjectOrdering.groupedByCity(projects).map(\.city)
    }

    private func count(newIDs: Set<String> = [], _ configure: (inout ProjectFilter) -> Void) -> Int {
        var filter = ProjectFilter()
        configure(&filter)
        return filter.apply(to: projects, newIDs: newIDs).count
    }

    @Test func defaultShowsEverything() {
        #expect(count { _ in } == 51)
        #expect(!ProjectFilter().hasActiveFilters)
    }

    @Test func buyableOnly() {
        #expect(count { $0.buyableOnly = true } == 10)
    }

    @Test(arguments: [(Status.onMarket, 2), (.underConstruction, 8), (.approved, 16), (.inReview, 22), (.completed, 3)])
    func singleStatus(status: Status, expected: Int) {
        #expect(count { $0.show(only: [status]) } == expected)
    }

    @Test func combinedFilters() {
        #expect(count {
            $0.show(onlyCities: ["Cupertino"], among: cities)
            $0.show(only: [.inReview])
        } == 11)
        #expect(count {
            $0.show(only: [.splitBuild])
            $0.buyableOnly = true
        } == 8)
        #expect(count {
            $0.show(onlyCities: ["Santa Clara", "San Jose"], among: cities)
            $0.show(only: [.approved, .inReview])
            $0.show(only: [.splitOnly, .split])
        } == 6)
    }

    @Test(arguments: [("AL Homes", 4), ("san ramon", 1), ("bldg23662", 1), ("PL-2024", 1), ("cozette", 2), ("no such place", 0)])
    func search(query: String, expected: Int) {
        #expect(count { $0.searchText = query } == expected)
    }

    @Test func onlyNew() {
        let newIDs: Set<String> = ["mv-snow", "cu-tula"]
        #expect(count(newIDs: newIDs) { $0.onlyNew = true } == 2)
        #expect(count(newIDs: newIDs) {
            $0.onlyNew = true
            $0.buyableOnly = true
        } == 1)
        #expect(count { $0.onlyNew = true } == 0)
        var filter = ProjectFilter()
        filter.onlyNew = true
        #expect(filter.hasActiveFilters)
        filter.resetFilters()
        #expect(!filter.onlyNew)
    }
}

struct HomesOrderingTests {
    let projects: [Project]

    init() throws {
        projects = try DatasetLoader.loadBundled().projects
    }

    @Test func groupsFollowFixedCityOrder() {
        let groups = ProjectOrdering.groupedByCity(projects)
        #expect(groups.map(\.city) == ["Mountain View", "Sunnyvale", "Cupertino", "Santa Clara", "San Jose"])
        #expect(groups.map(\.projects.count) == [6, 11, 19, 11, 4])
    }

    @Test func newListingsComeFirstInTheirCity() throws {
        let groups = ProjectOrdering.groupedByCity(projects, newIDs: ["sj-eden"])
        let sanJose = try #require(groups.first { $0.city == "San Jose" })
        #expect(sanJose.projects.first?.id == "sj-eden")
        let plain = try #require(ProjectOrdering.groupedByCity(projects).first { $0.city == "San Jose" })
        #expect(plain.projects.first?.status == .onMarket)
    }

    @Test func buyableFirstTour() {
        let tour = ProjectOrdering.tour(projects, order: .buyableFirst)
        #expect(tour.prefix(2).allSatisfy { $0.status == .onMarket })
        #expect(tour.dropFirst(2).prefix(8).allSatisfy { $0.status == .underConstruction })
    }

    @Test func labelsAvoidEachOther() {
        let items = projects.compactMap { project in
            project.jsonCoordinate.map { LabelLayout.Item(id: project.id, coordinate: $0, priority: project.status.priority) }
        }
        #expect(LabelLayout.labeledIDs(for: items, cameraDistance: 5_000, selectedID: nil).isEmpty)
        let labeled = LabelLayout.labeledIDs(for: items, cameraDistance: 350, selectedID: "cu-cozette-60")
        #expect(labeled.contains("cu-cozette-60"))
        #expect(!labeled.contains("cu-cozette-61"))
    }

    @Test func overviewFitsTheData() throws {
        let sb9 = try #require(OverviewCamera.fitting(projects.compactMap(\.jsonCoordinate)))
        #expect((37.30...37.40).contains(sb9.centerCoordinate.latitude))
        #expect((20_000...40_000).contains(sb9.distance))
        #expect(sb9.heading == 0)
        #expect(OverviewCamera.fitting([]) == nil)
    }
}
