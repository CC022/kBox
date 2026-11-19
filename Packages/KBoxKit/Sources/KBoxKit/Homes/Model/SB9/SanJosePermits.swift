import Foundation

/// San José's open data portal (CKAN): building permit datasets, updated daily, searched for SB9 wording.
///
/// The datasets also carry owner, applicant and contractor names; `Row` simply has no fields for them,
/// so they are never decoded.
enum SanJosePermits {
    static let api = URL(string: "https://data.sanjoseca.gov/api/3/action/datastore_search")!

    /// Active Building Permits, Building Permits Under Inspection, Expired Building Permits.
    static let resources = [
        "761b7ae8-3be1-4ad6-923d-c7af6404a904",
        "89ccdad9-7309-4826-a5f3-2fcf1fcb20fa",
        "df4b8461-0c7a-4d16-b85d-ff7f71c5fed5",
    ]
    static let queries = ["SB9", "LOT SPLIT", "URBAN LOT"]
    static let sb9Wording = #"\bSB[\s-]?9\b|LOT SPLIT|URBAN LOT"#

    struct Response: Decodable {
        struct Result: Decodable { let records: [Row] }
        let success: Bool
        let result: Result?
    }

    /// Only these columns are read.
    struct Row: Decodable {
        let Status: String?
        let gx_location: String?
        let FOLDERNUMBER: String?
        let FOLDERDESC: String?
        let FOLDERNAME: String?
        let WORKDESCRIPTION: String?
        let ISSUEDATE: String?
        let FINALDATE: String?
    }

    static func fetch(session: URLSession = .shared) async throws -> [PermitRecord] {
        var records: [String: PermitRecord] = [:]
        for resource in resources {
            for query in queries {
                var components = URLComponents(url: api, resolvingAgainstBaseURL: false)!
                components.queryItems = [
                    URLQueryItem(name: "resource_id", value: resource),
                    URLQueryItem(name: "q", value: query),
                    URLQueryItem(name: "limit", value: "500"),
                ]
                let request = URLRequest(url: components.url!, timeoutInterval: 20)
                let (data, response) = try await session.data(for: request)
                try PermitHTTP.check(response)
                for record in try parse(data) {
                    // The same permit can be in two datasets (active, then under inspection): keep the later stage.
                    if let existing = records[record.number],
                       PermitStatus.progress(existing.status ?? .inReview) >= PermitStatus.progress(record.status ?? .inReview) {
                        continue
                    }
                    records[record.number] = record
                }
            }
        }
        return Array(records.values)
    }

    static func parse(_ data: Data) throws -> [PermitRecord] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.success, let rows = response.result?.records else { throw PermitError.unexpectedResponse }
        return rows.compactMap(record(from:))
    }

    static func record(from row: Row) -> PermitRecord? {
        guard let number = row.FOLDERNUMBER?.nilIfBlank, let location = row.gx_location?.nilIfBlank else { return nil }
        let words = [row.FOLDERNAME, row.WORKDESCRIPTION].compactMap { $0 }.joined(separator: " ")
        guard words.range(of: sb9Wording, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        let address = StreetAddress.streetLine(location)
        guard StreetAddress.parts(address) != nil else { return nil }
        return PermitRecord(
            source: .sanJose,
            number: number,
            kind: .building,
            typeLabel: row.FOLDERDESC?.nilIfBlank ?? "Building Permit",
            rawStatus: row.Status ?? "",
            address: address,
            applied: nil,
            issued: date(row.ISSUEDATE),
            finaled: date(row.FINALDATE),
            splitsLot: words.range(of: "LOT SPLIT|URBAN LOT", options: [.regularExpression, .caseInsensitive]) != nil,
            buildsHomes: words.range(of: #"NEW|CONSTRUCT|DUPLEX|SFR|DWELLING|ADU"#, options: [.regularExpression, .caseInsensitive]) != nil
        )
    }

    /// "8/3/2026 12:00:00 AM"
    static func date(_ text: String?) -> Date? {
        guard let text = text?.nilIfBlank else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        formatter.dateFormat = "M/d/yyyy h:mm:ss a"
        return formatter.date(from: text)
    }
}

enum PermitError: LocalizedError, Equatable {
    case http(Int)
    case unexpectedResponse
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .http(let code): "服务器返回 HTTP \(code)"
        case .unexpectedResponse: "返回的内容和预期不一样，可能是系统改版了"
        case .rateLimited: "请求太频繁，被暂时限流了"
        }
    }
}

enum PermitHTTP {
    static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 429 { throw PermitError.rateLimited }
        if !(200..<300).contains(http.statusCode) { throw PermitError.http(http.statusCode) }
    }
}
