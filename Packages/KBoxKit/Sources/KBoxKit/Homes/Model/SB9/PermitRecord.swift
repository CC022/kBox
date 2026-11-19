import Foundation

/// The city systems SB9 data comes from. Mountain View has no public search (ePermitsMV needs a login) and
/// Santa Clara's Accela has no SB9 record type (finding them means paging through every planning record, and
/// it rate-limits after about twenty requests), so those two stay as maintained by hand in the bundled snapshot.
enum PermitSource: String, CaseIterable, Identifiable, Codable, CodingKeyRepresentable, Sendable {
    case sanJose = "San Jose"
    case cupertino = "Cupertino"
    case santaClara = "Santa Clara"
    case sunnyvale = "Sunnyvale"
    case mountainView = "Mountain View"

    var id: String { rawValue }
    var city: String { rawValue }

    /// Chinese short name for the status line.
    var shortName: String {
        switch self {
        case .sanJose: "圣何塞"
        case .cupertino: "库比蒂诺"
        case .santaClara: "圣克拉拉"
        case .sunnyvale: "森尼韦尔"
        case .mountainView: "山景城"
        }
    }

    /// Where the data is read from, for the about page.
    var systemName: String {
        switch self {
        case .sanJose: "San José 开放数据（data.sanjoseca.gov）"
        case .cupertino: "Cupertino Accela 公开查询"
        case .santaClara: "Accela 公开查询没有 SB9 记录类型，要翻遍全部规划记录，且很快会被限流，手动维护"
        case .sunnyvale: "Sunnyvale E-OneStop（EnerGov）公开查询"
        case .mountainView: "没有公开查询接口，手动维护"
        }
    }

    /// Fetched automatically on launch; the others only come from the snapshot.
    static let automatic: [PermitSource] = [.sanJose, .cupertino, .sunnyvale]
}

/// One record from a city's public permit system.
///
/// Only public, non-personal fields are kept: no owner, applicant, contractor or staff names, and no free-text
/// descriptions (those can name people). What the description says is reduced to the flags below at parse time.
struct PermitRecord: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Planning approval, lot split or parcel map.
        case planning
        /// Building permit.
        case building
    }

    var source: PermitSource
    /// Record number, e.g. MTM-2025-010, PLNG-2025-0515, 2026-116995-RS.
    var number: String
    var kind: Kind
    /// The system's record type, a fixed category such as "Ministerial Tentative Map".
    var typeLabel: String
    /// Status as the city shows it, e.g. "In Review", "Active - Issued".
    var rawStatus: String
    /// Street address as the city writes it, e.g. "909 ELIZABETH WY".
    var address: String
    var applied: Date?
    var issued: Date?
    var finaled: Date?
    /// The record splits a lot (urban lot split, parcel map).
    var splitsLot: Bool
    /// The record builds homes (new house, duplex, two-unit development).
    var buildsHomes: Bool

    /// Progress the record shows, or nil when it went nowhere (cancelled, withdrawn, denied, expired).
    var status: Status? { PermitStatus.status(kind: kind, raw: rawStatus, finaled: finaled) }
}

enum PermitStatus {
    /// Maps a city's status words to the app's progress. Planning records stop at "approved";
    /// building permits go on to "under construction" and "completed".
    static func status(kind: PermitRecord.Kind, raw: String, finaled: Date?) -> Status? {
        let s = raw.lowercased()
        if s.contains("cancel") || s.contains("withdr") || s.contains("void") || s.contains("denied")
            || s.contains("expired") || s.contains("revoked") {
            return nil
        }
        // "Incomplete" (an application still missing material) also contains "complete".
        if s.contains("incomplete") || s.contains("returned") {
            return kind == .building ? .approved : .inReview
        }
        switch kind {
        case .building:
            if finaled != nil || s.contains("final") || s.contains("closed") || s.contains("complete") { return .completed }
            if s.contains("issued") || s.contains("active") || s.contains("inspection") { return .underConstruction }
            return .approved
        case .planning:
            if s.contains("approv") || s.contains("complete") || s.contains("issued") || s.contains("inspection")
                || s.contains("recorded") || s.contains("final") || s.contains("closed") {
                return .approved
            }
            return .inReview
        }
    }

    /// How far along a status is; statuses only move forward when records are merged.
    static func progress(_ status: Status) -> Int {
        switch status {
        case .inReview: 0
        case .approved: 1
        case .underConstruction: 2
        case .completed: 3
        case .onMarket, .inContract: 4
        }
    }
}

/// Matching addresses across systems: "1268  EDEN AV  , SAN JOSE CA 95117", "1268 Eden Ave", "1268 EDEN AVE".
enum StreetAddress {
    private static let suffixes: [String: String] = [
        "AVENUE": "AVE", "AV": "AVE", "STREET": "ST", "ROAD": "RD", "DRIVE": "DR", "LANE": "LN", "COURT": "CT",
        "CIRCLE": "CIR", "BOULEVARD": "BLVD", "WAY": "WAY", "WY": "WAY", "PLACE": "PL", "TERRACE": "TER",
        "PARKWAY": "PKWY", "HIGHWAY": "HWY",
    ]
    private static let directions: [String: String] = ["NORTH": "N", "SOUTH": "S", "EAST": "E", "WEST": "W"]

    /// The street line before any city, state or ZIP, without a unit.
    static func streetLine(_ address: String) -> String {
        var line = address.split(separator: ",").first.map(String.init) ?? address
        // EnerGov writes "909 ELIZABETH WY SUNNYVALE CA 94087" without a comma.
        line = line.replacingOccurrences(
            of: #"\s+(SAN JOSE|SUNNYVALE|CUPERTINO|SANTA CLARA|MOUNTAIN VIEW)\s+CA\b.*$"#, with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        // "309 N SUNNYVALE AV Unit: 1", "12 MAIN ST #B", "117 SCHARFF AV 2"
        line = line.replacingOccurrences(of: #"\s+(UNIT|APT|STE|SUITE)\s*:?\s*\S+\s*$"#, with: "",
                                         options: [.regularExpression, .caseInsensitive])
        line = line.replacingOccurrences(of: #"\s+#\s*\S+\s*$"#, with: "", options: .regularExpression)
        let words = line.split(whereSeparator: \.isWhitespace)
        if words.count > 2, Int(words.last!) != nil, suffixes.keys.contains(words[words.count - 2].uppercased())
            || suffixes.values.contains(words[words.count - 2].uppercased()) {
            line = words.dropLast().joined(separator: " ")
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// "1268 EDEN AVE": upper case, single spaces, standard suffixes and directions.
    static func normalized(_ address: String) -> String {
        streetLine(address).uppercased()
            .replacingOccurrences(of: ".", with: "")
            .split(whereSeparator: \.isWhitespace)
            .map { word in suffixes[String(word)] ?? directions[String(word)] ?? String(word) }
            .joined(separator: " ")
    }

    /// House number and the rest of the street, when the address starts with a number.
    static func parts(_ address: String) -> (number: Int, street: String)? {
        let words = normalized(address).split(separator: " ")
        guard let first = words.first, let number = Int(first), words.count > 1 else { return nil }
        // A trailing unit number ("117 SCHARFF AVE 2") is not part of the street.
        var rest = Array(words.dropFirst())
        if rest.count > 1, Int(rest.last!) != nil { rest.removeLast() }
        return (number, rest.joined(separator: " "))
    }

    /// The same lot, or the new lot next to it that an SB9 split created: same street and side, numbers close.
    static func isSameOrSplitLot(_ a: String, _ b: String) -> Bool {
        guard let pa = parts(a), let pb = parts(b), pa.street == pb.street else { return false }
        return pa.number == pb.number || (pa.number % 2 == pb.number % 2 && abs(pa.number - pb.number) <= 4)
    }

    /// "1268 Eden Ave" from "1268  EDEN AV".
    static func display(_ address: String) -> String {
        normalized(address).split(separator: " ").map { word -> String in
            let w = String(word)
            if w.count <= 1 || ["N", "S", "E", "W"].contains(w) || w.first!.isNumber { return w }
            return w.prefix(1) + w.dropFirst().lowercased()
        }.joined(separator: " ")
    }
}
