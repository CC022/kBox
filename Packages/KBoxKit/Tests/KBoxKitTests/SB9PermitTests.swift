import Foundation
import Testing
@testable import KBoxKit

/// Reading the city permit systems and merging them into the snapshot. All inputs are made up.
struct PermitParsingTests {
    @Test(arguments: [
        (PermitRecord.Kind.planning, "In Review", Status.inReview),
        (.planning, "Pending", .inReview),
        (.planning, "Approved", .approved),
        (.planning, "Complete", .approved),
        (.building, "Active - Issued", .underConstruction),
        (.building, "UnderInspection", .underConstruction),
        (.building, "Finaled", .completed),
        (.building, "Plan Check", .approved),
        (.building, "Incomplete", .approved),
        (.planning, "Incomplete", .inReview),
        (.planning, "Comments – Returned to Applicant", .inReview),
    ])
    func statusMapping(kind: PermitRecord.Kind, raw: String, expected: Status) {
        #expect(PermitStatus.status(kind: kind, raw: raw, finaled: nil) == expected)
    }

    @Test(arguments: ["Cancelled", "Withdrawn", "Approval Expired", "Expired", "Denied", "VOID"])
    func deadRecordsHaveNoStatus(raw: String) {
        #expect(PermitStatus.status(kind: .planning, raw: raw, finaled: nil) == nil)
        #expect(PermitStatus.status(kind: .building, raw: raw, finaled: nil) == nil)
    }

    @Test func addresses() {
        #expect(StreetAddress.streetLine("1268  EDEN AV  , SAN JOSE CA 95117") == "1268  EDEN AV")
        #expect(StreetAddress.normalized("1268  EDEN AV  , SAN JOSE CA 95117") == "1268 EDEN AVE")
        #expect(StreetAddress.normalized("909 ELIZABETH WY SUNNYVALE CA 94087") == "909 ELIZABETH WAY")
        #expect(StreetAddress.normalized("309 N SUNNYVALE AV Unit: 1") == "309 N SUNNYVALE AVE")
        #expect(StreetAddress.normalized("117  SCHARFF AV 2 , SAN JOSE CA 95116") == "117 SCHARFF AVE")
        #expect(StreetAddress.normalized("11101 South Stelling Road") == "11101 S STELLING RD")
        #expect(StreetAddress.display("1268  EDEN AV") == "1268 Eden Ave")
    }

    /// An SB9 split adds a house number on the same side of the street; across the street is someone else.
    @Test func splitLots() {
        #expect(StreetAddress.isSameOrSplitLot("1411 San Ramon Ave", "1413 SAN RAMON AV"))
        #expect(StreetAddress.isSameOrSplitLot("117 SCHARFF AV", "119 Scharff Ave"))
        #expect(!StreetAddress.isSameOrSplitLot("19160 Cozette Ln", "19161 COZETTE LN"))
        #expect(!StreetAddress.isSameOrSplitLot("100 Main St", "120 Main St"))
        #expect(!StreetAddress.isSameOrSplitLot("100 Main St", "100 Oak St"))
    }

    /// The real data has owner, applicant and contractor names; they must never make it into a record.
    @Test func sanJoseDropsNamesAndOtherPermits() throws {
        let json = """
        {"success": true, "result": {"records": [
          {"Status": "Active", "gx_location": "100  EXAMPLE AV  , SAN JOSE CA 95100", "APPLICANT": "PAT EXAMPLE",
           "OWNERNAME": "SAM SAMPLE", "CONTRACTOR": "ACME BUILDERS", "FOLDERNUMBER": "2026-000001-RS",
           "FOLDERDESC": "1 & 2 Family Detached Dwellings", "FOLDERNAME": "(BEPM100%) NEW 2-STORY SFR PER SB9 LOT SPLIT",
           "WORKDESCRIPTION": "New Construction", "ISSUEDATE": "8/3/2026 12:00:00 AM", "FINALDATE": null},
          {"Status": "Active", "gx_location": "200  OTHER ST  , SAN JOSE CA 95100", "OWNERNAME": "SOMEONE",
           "FOLDERNUMBER": "2026-000002-RS", "FOLDERNAME": "REROOF", "WORKDESCRIPTION": "Reroof"}
        ]}}
        """
        let records = try SanJosePermits.parse(Data(json.utf8))
        let record = try #require(records.first)
        #expect(records.count == 1)
        #expect(record.number == "2026-000001-RS")
        #expect(record.address == "100  EXAMPLE AV")
        #expect(record.status == .underConstruction)
        #expect(record.splitsLot && record.buildsHomes)
        let encoded = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        for name in ["PAT EXAMPLE", "SAM SAMPLE", "ACME", "NEW 2-STORY"] {
            #expect(!encoded.contains(name))
        }
    }

    @Test func accelaResults() throws {
        let page = """
        <table id="ctl00_PlaceHolderMain_dgvPermitList_gdvPermitList">
          <tr class="ACA_TabRow_Header"><th></th><th>Date</th><th>Record Number</th><th>Record Type</th>
            <th>Project Name</th><th>Address</th><th>Status</th><th>Action</th></tr>
          <tr class="ACA_TabRow_Odd ACA_TabRow_Odd_FontSize"><td><input type="checkbox"/></td><td>09/03/2026</td>
            <td><a href="#"><span>MTM-2026-003</span></a></td><td>Ministerial Tentative Map</td><td></td>
            <td>100 EXAMPLE LN, Cupertino CA 95014-0000</td><td>In Review</td><td></td></tr>
          <tr class="ACA_TabRow_Even ACA_TabRow_Even_FontSize"><td></td><td>10/08/2025</td>
            <td>MTM-2025-009, EXC-2026-005</td><td>Ministerial Tentative Map</td><td></td>
            <td>102 EXAMPLE LN, Cupertino CA 95014-0000</td><td>Approved</td><td></td></tr>
        </table>
        <table class="aca_pagination"><tr><td><a href="javascript:__doPostBack('ctl00$PlaceHolderMain$dgvPermitList$gdvPermitList$ctl13$ctl04','')">Next &gt;</a></td></tr></table>
        <form><input type="hidden" name="__VIEWSTATE" value="abc&amp;def"/><input type="submit" name="go" value="Go"/>
        <select name="ctl00$x$ddl"><option value="a">A</option><option selected="selected" value="b">B</option></select></form>
        """
        let rows = AccelaPermits.rows(page)
        #expect(rows.count == 2)
        let records = rows.compactMap {
            AccelaPermits.record(from: $0, source: .cupertino, kind: .planning, splitsLot: true, buildsHomes: false)
        }
        #expect(records.map(\.number) == ["MTM-2026-003", "MTM-2025-009"])
        #expect(records.map(\.status) == [.inReview, .approved])
        #expect(records[0].address == "100 EXAMPLE LN")
        #expect(AccelaPermits.nextPageTarget(page) == "ctl00$PlaceHolderMain$dgvPermitList$gdvPermitList$ctl13$ctl04")
        let fields = AccelaPermits.formFields(page)
        #expect(fields["__VIEWSTATE"] == "abc&def")
        #expect(fields["ctl00$x$ddl"] == "b")
        #expect(fields["go"] == nil)
    }

    @Test func enerGovKeepsOnlySB9Projects() throws {
        let json = """
        {"Success": true, "Result": {"TotalPages": 1, "EntityResults": [
          {"CaseNumber": "PLNG-2025-0001", "CaseType": "Planning Project", "CaseWorkclass": "Planning Project",
           "CaseStatus": "Approved", "AddressDisplay": "100 EXAMPLE WY SUNNYVALE CA 94087", "ApplyDate": "2025-08-13T14:00:00",
           "Description": "SB-9/Urban Lot Split: two lots for Pat Example"},
          {"CaseNumber": "PLNG-2025-0002", "CaseType": "Planning Project", "CaseStatus": "Pending",
           "AddressDisplay": "456 W OLIVE AV SUNNYVALE CA 94086", "ApplyDate": "2025-01-31T00:00:00",
           "Description": "Introduce an Ordinance to amend the SB 9 rules"},
          {"CaseNumber": "19980337", "CaseType": "Planning Project", "CaseStatus": "Approved",
           "AddressDisplay": "1 OLD CT Sunnyvale CA", "ApplyDate": "1998-05-01T00:00:00", "Description": "Tentative Parcel Map for lot split (SB9)"},
          {"CaseNumber": "ENG-2026-0001", "CaseType": "Engineering Project", "CaseStatus": "Finaled",
           "AddressDisplay": "100 EXAMPLE WY SUNNYVALE CA 94087", "ApplyDate": "2026-03-09T00:00:00", "FinalDate": "2026-05-01T00:00:00",
           "Description": "Parcel map for SB9 urban lot split"},
          {"CaseNumber": "BLDG-2026-0001", "CaseType": "Building Project", "CaseStatus": "Active - Issued",
           "AddressDisplay": "100 EXAMPLE WY SUNNYVALE CA 94087", "ApplyDate": "2026-04-01T00:00:00", "IssueDate": "2026-06-01T00:00:00",
           "Description": "New SFR on SB-9 lot 2"}
        ]}}
        """
        let records = try EnerGovPermits.parse(Data(json.utf8), kind: .planning).records
        #expect(records.map(\.number) == ["PLNG-2025-0001", "ENG-2026-0001", "BLDG-2026-0001"])
        #expect(records.map(\.kind) == [.planning, .planning, .building])
        #expect(records.map(\.status) == [.approved, .approved, .underConstruction])
        #expect(records[0].address == "100 EXAMPLE WY")
        let encoded = String(decoding: try JSONEncoder().encode(records), as: UTF8.self)
        #expect(!encoded.contains("Pat Example"))
    }

    @Test func enerGovRequestKeepsEveryModulePaged() throws {
        let template: [String: Any] = ["Keyword": "", "PlanCriteria": ["PlanNumber": NSNull()], "PermitCriteria": [:] as [String: Any]]
        let body = try EnerGovPermits.criteria(from: template, keyword: "SB-9", filterModule: 3, page: 2)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["Keyword"] as? String == "SB-9")
        #expect(json["FilterModule"] as? Int == 3)
        #expect((json["PlanCriteria"] as? [String: Any])?["PageNumber"] as? Int == 2)
        #expect((json["PermitCriteria"] as? [String: Any])?["SortBy"] as? String == "relevance")
    }
}

struct SB9MergerTests {
    private func record(_ number: String, _ address: String, _ source: PermitSource = .sunnyvale,
                        kind: PermitRecord.Kind = .planning, status: String = "Approved",
                        splits: Bool = true, builds: Bool = false, applied: Date? = nil) -> PermitRecord {
        PermitRecord(source: source, number: number, kind: kind, typeLabel: "Planning Project", rawStatus: status,
                     address: address, applied: applied, issued: nil, finaled: nil, splitsLot: splits, buildsHomes: builds)
    }

    private let snapshot = [
        Project(id: "sv-a", address: "909 Elizabeth Wy", city: "Sunnyvale", lat: 37.35, lng: -122.0,
                status: .approved, type: .splitBuild, records: ["PLNG-2025-0515"], summary: "手写概况",
                redfin: URL(string: "https://www.redfin.com/x")),
        Project(id: "mv-b", address: "1411 San Ramon Ave", city: "Mountain View", lat: 37.4, lng: -122.08,
                status: .onMarket, type: .splitBuild, price: 2_000_000, records: ["PL-2022-159"]),
    ]

    @Test func matchedByNumberKeepsCuratedFieldsAndAdvances() throws {
        let merged = SB9Merger.merge(snapshot: snapshot, records: [
            record("BLDG-2026-1037", "909 ELIZABETH WY", kind: .building, status: "Active - Issued"),
            record("PLNG-2025-0515", "909 ELIZABETH WY"),
        ])
        let project = try #require(merged.first { $0.id == "sv-a" })
        #expect(project.status == .underConstruction)
        #expect(project.records == ["PLNG-2025-0515", "BLDG-2026-1037"])
        #expect(project.summary == "手写概况")
        #expect(project.redfin != nil && project.lat == 37.35)
        #expect(merged.count == 2)
    }

    @Test func statusNeverGoesBack() {
        #expect(SB9Merger.advanced(.underConstruction, by: [record("X", "1 A ST", status: "In Review")]) == .underConstruction)
        #expect(SB9Merger.advanced(.onMarket, by: [record("X", "1 A ST", kind: .building, status: "Finaled")]) == .onMarket)
        #expect(SB9Merger.advanced(.inReview, by: [record("X", "1 A ST", status: "Withdrawn")]) == .inReview)
    }

    @Test func newProjectsAreGroupedAndMarked() throws {
        let merged = SB9Merger.merge(snapshot: snapshot, records: [
            record("PLNG-2026-0001", "100 EXAMPLE AV", status: "Pending", applied: Date(timeIntervalSince1970: 1_780_000_000)),
            record("BLDG-2026-0002", "102 EXAMPLE AV", kind: .building, status: "Active - Issued", splits: false, builds: true,
                   applied: Date(timeIntervalSince1970: 1_790_000_000)),
            record("PLNG-2026-0003", "101 EXAMPLE AV", status: "Cancelled"),
        ])
        let found = merged.filter(\.autoDiscovered)
        let project = try #require(found.first)
        #expect(found.count == 1)
        #expect(project.id == "auto-sunnyvale-100-example-ave")
        #expect(project.address == "100 Example Ave")
        #expect(project.status == .underConstruction)
        #expect(project.type == .splitBuild)
        #expect(project.records == ["PLNG-2026-0001", "BLDG-2026-0002"])
        #expect(project.jsonCoordinate == nil)
        #expect(project.summary.hasPrefix("自动发现：森尼韦尔"))
    }

    @Test func otherCitiesNeverMatch() {
        let merged = SB9Merger.merge(snapshot: snapshot, records: [record("PL-2022-159", "1411 SAN RAMON AV", .sanJose)])
        #expect(merged.filter(\.autoDiscovered).count == 1)
        #expect(merged.first { $0.id == "mv-b" }?.records == ["PL-2022-159"])
    }

    @Test func numbersCompareLoosely() {
        #expect(SB9Merger.sameNumber("MP 2022-3342", "MP2022-3342"))
        #expect(!SB9Merger.sameNumber("PL-2022-159", "PL-2022-1590"))
    }
}

struct SB9FetcherTests {
    private func record(_ source: PermitSource, _ number: String) -> PermitRecord {
        PermitRecord(source: source, number: number, kind: .planning, typeLabel: "T", rawStatus: "In Review",
                     address: "100 EXAMPLE AV", applied: nil, issued: nil, finaled: nil, splitsLot: true, buildsHomes: false)
    }

    /// A city that fails falls back to its own last read; the others are unaffected.
    @Test func oneCityFailingDoesNotStopTheOthers() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kbox-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = JSONFileStore(url: url)

        let first = await SB9Fetcher.load(snapshot: [], cache: cache) { source in [record(source, "\(source.rawValue)-1")] }
        #expect(first.statuses.filter { if case .live = $0.state { true } else { false } }.count == PermitSource.automatic.count)

        let second = await SB9Fetcher.load(snapshot: [], cache: cache) { source in
            if source == .cupertino { throw PermitError.rateLimited }
            if source == .sunnyvale { throw PermitError.http(500) }
            return [record(source, "\(source.rawValue)-2")]
        }
        let byCity = Dictionary(uniqueKeysWithValues: second.statuses.map { ($0.source, $0) })
        if case .live = byCity[.sanJose]?.state {} else { Issue.record("San Jose should be live") }
        if case .cached = byCity[.cupertino]?.state {} else { Issue.record("Cupertino should use its cache") }
        #expect(byCity[.cupertino]?.error == PermitError.rateLimited.localizedDescription)
        #expect(byCity[.mountainView]?.isManual == true)
        #expect(byCity[.santaClara]?.isManual == true)
        // San Jose's new read, and Cupertino's and Sunnyvale's cached ones.
        #expect(Set(second.records.map(\.number)) == ["San Jose-2", "Cupertino-1", "Sunnyvale-1"])
    }
}
