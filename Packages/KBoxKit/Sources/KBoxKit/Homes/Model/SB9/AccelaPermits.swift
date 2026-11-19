import Foundation

/// Accela Citizen Access general search, as the public "Search Records" page does it (no login):
/// load the page, post the form with a record type and a date range, then follow "Next >" through the results.
///
/// The results table has date, record number, type, project name, address and status; nothing else is read.
struct AccelaPermits: Sendable {
    let source: PermitSource
    /// Agency code in the URL, e.g. CUPERTINO.
    let agency: String
    let module: String
    /// Record types to search, as the form's option values; each is one search.
    let recordTypes: [(value: String, kind: PermitRecord.Kind, splitsLot: Bool, buildsHomes: Bool)]
    /// Records opened since (SB9 took effect on 2022-01-01).
    var since = DateComponents(calendar: .current, year: 2021, month: 12, day: 1).date!
    /// Pause between requests, to stay well below the site's rate limit.
    var pause: Duration = .milliseconds(600)
    var maxPages = 12

    /// Cupertino gives SB9 its own record types: MTM (Ministerial Tentative Map, the urban lot split)
    /// and MMP (Miscellaneous Ministerial Permit, the homes).
    static let cupertino = AccelaPermits(
        source: .cupertino, agency: "CUPERTINO", module: "Planning",
        recordTypes: [
            ("Planning/Urban Lot Split Prelim. Rev./NA/na", .planning, true, false),
            ("Planning/Misc. Ministerial Prelim. Rev./NA/na", .planning, false, true),
        ]
    )

    private var origin: String { "https://aca-prod.accela.com" }
    private var pageURL: URL {
        URL(string: "\(origin)/\(agency)/Cap/CapHome.aspx?module=\(module)&TabName=\(module)")!
    }
    private static let field = "ctl00$PlaceHolderMain$generalSearchForm$"

    func fetch() async throws -> [PermitRecord] {
        // A session of its own, for the ASP.NET session cookie.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        var records: [PermitRecord] = []
        for type in recordTypes {
            var page = try await get(session)
            var form = Self.formFields(page)
            form[Self.field + "ddlGSPermitType"] = type.value
            form[Self.field + "txtGSStartDate"] = Self.formDate(since)
            form[Self.field + "txtGSEndDate"] = Self.formDate(.now)
            form["__EVENTTARGET"] = "ctl00$PlaceHolderMain$btnNewSearch"
            form["__EVENTARGUMENT"] = ""
            try await Task.sleep(for: pause)
            page = try await post(form, session)

            for _ in 0..<maxPages {
                records += Self.rows(page).compactMap {
                    Self.record(from: $0, source: source, kind: type.kind, splitsLot: type.splitsLot, buildsHomes: type.buildsHomes)
                }
                guard let next = Self.nextPageTarget(page) else { break }
                var form = Self.formFields(page)
                form["__EVENTTARGET"] = next
                form["__EVENTARGUMENT"] = ""
                try await Task.sleep(for: pause)
                page = try await post(form, session)
            }
        }
        return records
    }

    private func get(_ session: URLSession) async throws -> String {
        var request = URLRequest(url: pageURL)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try PermitHTTP.check(response)
        return String(decoding: data, as: UTF8.self)
    }

    /// Accela rejects posts without Referer and Origin (its CSRF check).
    private func post(_ form: [String: String], _ session: URLSession) async throws -> String {
        var request = URLRequest(url: pageURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.httpBody = Self.encode(form)
        let (data, response) = try await session.data(for: request)
        try PermitHTTP.check(response)
        let page = String(decoding: data, as: UTF8.self)
        if page.contains("cross-site request forgery") { throw PermitError.unexpectedResponse }
        return page
    }

    // MARK: - Page parsing

    /// Every input and select of the form with its current value; buttons and checkboxes left out.
    static func formFields(_ page: String) -> [String: String] {
        var fields: [String: String] = [:]
        for tag in HTMLScraping.matches(#"<input[^>]*>"#, in: page).map({ $0[0] }) {
            guard let name = attribute("name", of: tag) else { continue }
            let type = attribute("type", of: tag)?.lowercased() ?? "text"
            if ["submit", "button", "image", "checkbox", "radio"].contains(type) { continue }
            fields[name] = decode(attribute("value", of: tag) ?? "")
        }
        for select in HTMLScraping.matches(#"<select[^>]*name="([^"]+)"[^>]*>(.*?)</select>"#, in: page) {
            let options = HTMLScraping.matches(#"<option([^>]*)>"#, in: select[2]).map { $0[1] }
            let chosen = options.first { $0.contains("selected") }
            fields[decode(select[1])] = chosen.flatMap { attribute("value", of: $0) }.map(decode) ?? ""
        }
        return fields
    }

    /// Result rows as column name → text, using the table's header row.
    static func rows(_ page: String) -> [[String: String]] {
        guard let start = page.range(of: #"id="ctl00_PlaceHolderMain_dgvPermitList_gdvPermitList""#) else { return [] }
        var table = String(page[start.upperBound...])
        if let end = table.range(of: #"class="aca_pagination""#) ?? table.range(of: "</table>") {
            table = String(table[..<end.lowerBound])
        }
        let headers = HTMLScraping.matches(#"<th[^>]*>(.*?)</th>"#, in: table).map { HTMLScraping.text($0[1]) }
        return HTMLScraping.matches(#"<tr[^>]*class="ACA_TabRow_(?:Odd|Even)[^"]*"[^>]*>(.*?)</tr>"#, in: table).map { row in
            let cells = HTMLScraping.matches(#"<td[^>]*>(.*?)</td>"#, in: row[1]).map { HTMLScraping.text($0[1]) }
            var named: [String: String] = [:]
            for (header, cell) in zip(headers, cells) where !header.isEmpty {
                named[header] = cell
            }
            return named
        }
    }

    static func record(from row: [String: String], source: PermitSource, kind: PermitRecord.Kind,
                       splitsLot: Bool, buildsHomes: Bool) -> PermitRecord? {
        // "MTM-2025-009, EXC-2026-005": the first is the record, the rest are related ones.
        guard let number = row["Record Number"]?.split(separator: ",").first.map({ $0.trimmingCharacters(in: .whitespaces) }),
              !number.isEmpty,
              let address = row["Address"].map(StreetAddress.streetLine), StreetAddress.parts(address) != nil
        else { return nil }
        return PermitRecord(
            source: source, number: number, kind: kind,
            typeLabel: row["Record Type"] ?? "",
            rawStatus: row["Status"] ?? "",
            address: address,
            applied: row["Date"].flatMap(parseDate),
            issued: nil, finaled: nil,
            splitsLot: splitsLot, buildsHomes: buildsHomes
        )
    }

    /// The postback target of the "Next >" link, if there is another page.
    static func nextPageTarget(_ page: String) -> String? {
        HTMLScraping.matches(#"__doPostBack\((?:'|&#39;)([^'&]*gdvPermitList[^'&]*)(?:'|&#39;),(?:'|&#39;)(?:'|&#39;)\)"[^>]*>\s*Next"#, in: page)
            .first.map { $0[1] }
    }

    // MARK: - Helpers

    private static func attribute(_ name: String, of tag: String) -> String? {
        HTMLScraping.matches(#"\b\#(name)="([^"]*)""#, in: tag).first?[1]
    }

    private static func decode(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private static func encode(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        let body = form.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    static func formDate(_ date: Date) -> String {
        dateFormatter().string(from: date)
    }

    static func parseDate(_ text: String) -> Date? {
        dateFormatter().date(from: text)
    }

    /// MM/dd/yyyy in Pacific time, as the form and the results use.
    private static func dateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        formatter.dateFormat = "MM/dd/yyyy"
        return formatter
    }
}
