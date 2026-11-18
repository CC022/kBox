import CoreLocation
import Foundation

enum AroError: LocalizedError, Equatable {
    /// The pages came back but no listing could be read: the site was most likely redesigned.
    case layoutChanged
    case badResponse(Int)

    var errorDescription: String? {
        switch self {
        case .layoutChanged: "官网改版了，解析不出房源。"
        case .badResponse(let code): "官网返回了错误（HTTP \(code)）。"
        }
    }
}

/// One Aro listing: only the public listing fields shown on aro.homes, nothing else from the page.
/// This is all that is cached on disk or bundled (Resources/aro-snapshot.json); raw HTML is never stored.
struct AroHome: Codable, Equatable, Sendable {
    var name: String
    var city: String
    var price: Int?
    var sqft: Int?
    var lat: Double?
    var lng: Double?
    var status: Status
    var openHouse: String?
    var photo: URL?
    /// Path of the listing page under aro.homes/listings/.
    var slug: String?

    var id: String { "aro-" + AroParser.normalizedName(name) }

    var project: Project {
        Project(
            id: id,
            address: name,
            city: city,
            lat: lat,
            lng: lng,
            status: status,
            type: .newBuild,
            developer: "Aro Homes",
            price: price,
            summary: AroParser.summary(status: status, sqft: sqft),
            sqft: sqft,
            openHouse: openHouse,
            photo: photo,
            listingURL: slug.map { AroParser.baseURL.appending(path: "listings/\($0)") }
                ?? AroParser.baseURL.appending(path: "buy-an-aro-home")
        )
    }
}

/// A set of listings and when they were fetched; the format of both the cache and the bundled snapshot.
struct AroSnapshot: Codable, Sendable {
    var fetchedAt: Date
    var homes: [AroHome]
}

/// Reads two pages of aro.homes.
///
/// - `buy-an-aro-home` ends with a hidden `#vb-data` list: one `data-vb="item"` per home, with fields as
///   `<span data-f="name|address|price|lat|lng|sqft|ohsath|ohsunh">` and `<img data-f="img">`.
/// - `our-homes` groups homes by status: `<div data-status="On Market|In Contract|Coming Soon|Sold"
///   class="oh-strip-list …">`, each home with an `oh-strip-name` and `oh-home-slug`. The two pages use
///   different slugs, so homes are matched by normalized name.
enum AroParser {
    static let baseURL = URL(string: "https://www.aro.homes")!

    static let legend = Legend(
        status: [
            Status.onMarket.rawValue: "在售",
            Status.inContract.rawValue: "签约中",
            Status.underConstruction.rawValue: "即将上市（在建）",
            Status.completed.rawValue: "已售",
        ],
        type: [ProjectType.newBuild.rawValue: "Aro 新建独栋"]
    )

    static func parse(buyHTML: String, ourHomesHTML: String) throws -> [AroHome] {
        let statuses = statusesByName(ourHomesHTML)
        let items = matches(#"<div data-vb="item">(.*?)</div>"#, in: buyHTML).map { $0[1] }

        let homes = items.compactMap { item -> AroHome? in
            var fields: [String: String] = [:]
            for match in matches(#"<span data-f="(\w+)"[^>]*>(.*?)</span>"#, in: item) {
                fields[match[1]] = clean(match[2])
            }
            guard let name = fields["name"]?.nilIfBlank else { return nil }
            let entry = statuses[normalizedName(name)]
            return AroHome(
                name: name,
                city: city(fromAddress: fields["address"] ?? "") ?? "",
                price: digits(fields["price"]),
                sqft: digits(fields["sqft"]),
                lat: fields["lat"].flatMap(Double.init),
                lng: fields["lng"].flatMap(Double.init),
                status: entry?.status ?? .completed,
                openHouse: openHouse(saturday: fields["ohsath"], sunday: fields["ohsunh"]),
                photo: matches(#"<img[^>]*src="([^"]+)"[^>]*data-f="img""#, in: item).first.flatMap { URL(string: $0[1]) },
                slug: entry?.slug
            )
        }

        guard !homes.isEmpty else { throw AroError.layoutChanged }
        return homes
    }

    /// Homes whose coordinates are clearly off: shared with another home, or far from their city
    /// (two Menlo Park homes sit in San Jose on the site). These get geocoded from the address instead.
    static func suspiciousIDs(_ projects: [Project]) -> Set<String> {
        var result: Set<String> = []
        var byCoordinate: [String: [String]] = [:]
        for project in projects {
            guard let coordinate = project.jsonCoordinate else { continue }
            let key = String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude)
            byCoordinate[key, default: []].append(project.id)

            if let area = City.referenceAreas[project.city] {
                let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                let center = CLLocation(latitude: area.center.latitude, longitude: area.center.longitude)
                if here.distance(from: center) > area.radius {
                    result.insert(project.id)
                }
            }
        }
        for ids in byCoordinate.values where ids.count > 1 {
            result.formUnion(ids)
        }
        return result
    }

    /// "15 Maywood Lane, Menlo Park 94025" → "Menlo Park"; "2076 Coastland Avenue, San Jose, Ca 95125" → "San Jose".
    static func city(fromAddress address: String) -> String? {
        let parts = address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }
        let city = parts[1]
            .replacingOccurrences(of: #"\s*\b(CA|Ca|ca)\b"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\d{5}(-\d{4})?$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return city.isEmpty ? nil : city
    }

    static func normalizedName(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func summary(status: Status, sqft: Int?) -> String {
        let size = sqft.map { "约 \($0.groupedText) 尺，" } ?? ""
        let state = switch status {
        case .onMarket: "现房在售。"
        case .inContract: "已签约，等待过户。"
        case .underConstruction: "在建，即将上市，可以提前预订。"
        default: "已售出。"
        }
        return "Aro Homes 模块化新建独栋，\(size)\(state)"
    }

    // MARK: - Internals

    private static func statusesByName(_ html: String) -> [String: (status: Status, slug: String)] {
        let headers = matchRanges(#"<div data-status="([^"]*)" class="([^"]*)""#, in: html)
        var result: [String: (status: Status, slug: String)] = [:]

        for (index, header) in headers.enumerated() {
            guard header.groups[2].contains("oh-strip-list"), let status = status(fromLabel: header.groups[1]) else {
                continue
            }
            let end = index + 1 < headers.count ? headers[index + 1].range.lowerBound : html.endIndex
            let section = String(html[header.range.upperBound..<end])
            let names = matches(#"class="oh-strip-name">([^<]*)<"#, in: section).map { clean($0[1]) }
            let slugs = matches(#"class="oh-home-slug">([^<]*)<"#, in: section).map { clean($0[1]) }
            for (name, slug) in zip(names, slugs) where result[normalizedName(name)] == nil {
                result[normalizedName(name)] = (status, slug)
            }
        }
        return result
    }

    private static func status(fromLabel label: String) -> Status? {
        switch label.lowercased() {
        case "on market": .onMarket
        case "in contract": .inContract
        case "coming soon": .underConstruction
        case "sold": .completed
        default: nil
        }
    }

    private static func openHouse(saturday: String?, sunday: String?) -> String? {
        let days = [("周六", saturday), ("周日", sunday)].compactMap { label, hours in
            hours?.nilIfBlank.map { "\(label) \($0)" }
        }
        return days.isEmpty ? nil : days.joined(separator: " · ")
    }

    private static func digits(_ text: String?) -> Int? {
        text.flatMap { Int($0.filter(\.isNumber)) }
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        matchRanges(pattern, in: text).map(\.groups)
    }

    private static func matchRanges(_ pattern: String, in text: String) -> [(range: Range<String.Index>, groups: [String])] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let groups = (0..<match.numberOfRanges).map { i in
                Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
            }
            return (range, groups)
        }
    }
}
