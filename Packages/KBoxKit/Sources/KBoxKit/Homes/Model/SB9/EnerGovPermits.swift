import Foundation

/// Sunnyvale's E-OneStop (Tyler EnerGov) public search, the JSON API behind its "Search" page (no login).
///
/// Search is full-text and ranked by relevance across all years, so a few pages per keyword are read and
/// kept only when the description talks about SB9 and the case was opened after SB9 took effect.
/// Only number, type, status, address and dates are kept; descriptions are read for the SB9 test and dropped.
enum EnerGovPermits {
    static let api = URL(string: "https://sunnyvaleca-energovpub.tylerhost.net/apps/selfservice/api/energov/search")!
    static let tenant = "SunnyvaleCAProd"
    /// Plans (planning cases) and permits (building).
    static let searches: [(keyword: String, filterModule: Int, kind: PermitRecord.Kind)] = [
        ("SB-9", 3, .planning),
        ("Urban Lot Split", 3, .planning),
        ("DUO", 3, .planning),
        ("SB9", 2, .building),
        ("SB-9", 2, .building),
    ]
    static let pagesPerSearch = 3
    static let pageSize = 100
    static let sb9Wording = #"\bSB[\s-]?9\b|URBAN LOT SPLIT|\bULS\b|\bDUO\b|TWO[\s-]UNIT"#
    /// City-wide code changes mention SB9 too; they are not projects.
    static let notAProject = #"ORDINANCE|MUNICIPAL CODE|ZONING CODE|GENERAL PLAN"#
    static let since = DateComponents(calendar: .current, year: 2021, month: 12, day: 1).date!

    struct Response: Decodable {
        struct Result: Decodable {
            let EntityResults: [Row]
            let TotalPages: Int
        }
        let Success: Bool
        let Result: Result?
    }

    /// Only these fields are read.
    struct Row: Decodable {
        let CaseNumber: String?
        let CaseType: String?
        let CaseWorkclass: String?
        let CaseStatus: String?
        let AddressDisplay: String?
        let ApplyDate: String?
        let IssueDate: String?
        let FinalDate: String?
        let Description: String?
    }

    static func fetch(session: URLSession = .shared) async throws -> [PermitRecord] {
        let template = try await criteriaTemplate(session)
        var records: [String: PermitRecord] = [:]
        for search in searches {
            for page in 1...pagesPerSearch {
                let body = try criteria(from: template, keyword: search.keyword, filterModule: search.filterModule, page: page)
                var request = URLRequest(url: api.appending(path: "search"), timeoutInterval: 25)
                request.httpMethod = "POST"
                request.httpBody = body
                addHeaders(&request)
                let (data, response) = try await session.data(for: request)
                try PermitHTTP.check(response)
                let result = try parse(data, kind: search.kind)
                for record in result.records { records[record.number] = record }
                if page >= result.totalPages { break }
                try await Task.sleep(for: .milliseconds(300))
            }
        }
        return Array(records.values)
    }

    static func parse(_ data: Data, kind: PermitRecord.Kind) throws -> (records: [PermitRecord], totalPages: Int) {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.Success, let result = response.Result else { throw PermitError.unexpectedResponse }
        return (result.EntityResults.compactMap { record(from: $0, kind: kind) }, result.TotalPages)
    }

    static func record(from row: Row, kind: PermitRecord.Kind) -> PermitRecord? {
        guard let number = row.CaseNumber?.nilIfBlank, let address = row.AddressDisplay?.nilIfBlank else { return nil }
        let description = row.Description ?? ""
        guard description.range(of: sb9Wording, options: [.regularExpression, .caseInsensitive]) != nil,
              description.range(of: notAProject, options: [.regularExpression, .caseInsensitive]) == nil
        else { return nil }
        let applied = date(row.ApplyDate)
        if let applied, applied < since { return nil }
        let street = StreetAddress.streetLine(address)
        guard StreetAddress.parts(street) != nil else { return nil }
        // Engineering cases (parcel maps, encroachments) come up in permit searches too; only building
        // cases mean construction.
        let isBuilding = (row.CaseType ?? "").localizedCaseInsensitiveContains("building")
        return PermitRecord(
            source: .sunnyvale,
            number: number,
            kind: isBuilding ? .building : .planning,
            typeLabel: row.CaseWorkclass?.nilIfBlank ?? row.CaseType ?? "",
            rawStatus: row.CaseStatus ?? "",
            address: street,
            applied: applied,
            issued: date(row.IssueDate),
            finaled: date(row.FinalDate),
            splitsLot: description.range(of: #"LOT SPLIT|\bULS\b|PARCEL MAP|SUBDIVISION|TWO LOTS|2 LOTS"#,
                                         options: [.regularExpression, .caseInsensitive]) != nil,
            buildsHomes: isBuilding || description.range(of: #"\bDUO\b|NEW|CONSTRUCT|DWELLING|DUPLEX|TWO[\s-]UNIT"#,
                                                          options: [.regularExpression, .caseInsensitive]) != nil
        )
    }

    // MARK: - Request

    private static func addHeaders(_ request: inout URLRequest) {
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "tenantId")
        request.setValue(tenant, forHTTPHeaderField: "tenantName")
        request.setValue(tenant, forHTTPHeaderField: "Tyler-TenantUrl")
    }

    /// The empty search the page itself starts from.
    private static func criteriaTemplate(_ session: URLSession) async throws -> [String: Any] {
        var request = URLRequest(url: api.appending(path: "criteria"), timeoutInterval: 20)
        addHeaders(&request)
        let (data, response) = try await session.data(for: request)
        try PermitHTTP.check(response)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["Result"] as? [String: Any] else { throw PermitError.unexpectedResponse }
        return result
    }

    static func criteria(from template: [String: Any], keyword: String, filterModule: Int, page: Int) throws -> Data {
        var criteria = template
        let paging: [String: Any] = ["PageNumber": page, "PageSize": pageSize, "SortBy": "relevance", "SortAscending": false]
        criteria.merge(paging) { _, new in new }
        criteria.merge(["Keyword": keyword, "ExactMatch": false, "SearchModule": 1, "FilterModule": filterModule]) { _, new in new }
        // Each module has its own paging block; the server errors without them.
        for key in criteria.keys where key.hasSuffix("Criteria") {
            if var block = criteria[key] as? [String: Any] {
                block.merge(paging) { _, new in new }
                criteria[key] = block
            }
        }
        return try JSONSerialization.data(withJSONObject: criteria)
    }

    /// "2025-08-13T14:02:11.12" (Pacific time, no zone given).
    static func date(_ text: String?) -> Date? {
        guard let text = text?.nilIfBlank else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(text.prefix(10)))
    }
}
