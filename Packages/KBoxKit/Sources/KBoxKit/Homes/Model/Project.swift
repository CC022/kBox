import CoreLocation
import Foundation

/// The two data sets: SB9 lot splits (a bundled snapshot) and Aro Homes listings (fetched live from aro.homes).
enum DataSource: String, CaseIterable, Identifiable, Codable, CodingKeyRepresentable, Sendable {
    case sb9
    case aro

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sb9: "SB9"
        case .aro: "Aro"
        }
    }

    var listTitle: String {
        switch self {
        case .sb9: "SB9 项目"
        case .aro: "Aro 房源"
        }
    }

    var searchPrompt: String {
        switch self {
        case .sb9: "地址、开发商、许可编号"
        case .aro: "地址、城市"
        }
    }
}

/// Progress of a project. Raw values match the `status` field in the JSON.
enum Status: String, Codable, CaseIterable, Identifiable, Sendable {
    case onMarket
    /// Aro's "In Contract": has a buyer, so not "buyable".
    case inContract
    case underConstruction
    case approved
    case inReview
    case completed

    var id: String { rawValue }

    /// Kept by 只看能买的: on the market or still being built.
    var isBuyable: Bool { self == .onMarket || self == .underConstruction }

    /// Order in lists and tours, lower first.
    var priority: Int { Status.allCases.firstIndex(of: self) ?? Status.allCases.count }

    /// Used when the data set's legend has no name for it.
    var defaultName: String {
        switch self {
        case .onMarket: "在售"
        case .inContract: "签约中"
        case .underConstruction: "施工中"
        case .approved: "已批准·待开工"
        case .inReview: "审批中"
        case .completed: "已完工"
        }
    }
}

/// Kind of project. Raw values match the `type` field in the JSON.
enum ProjectType: String, Codable, CaseIterable, Identifiable, Sendable {
    case splitBuild
    case splitOnly
    case split
    case twoUnit
    /// A new single-family Aro home.
    case newBuild

    var id: String { rawValue }

    var defaultName: String {
        switch self {
        case .splitBuild: "分地并新建"
        case .splitOnly: "仅分地（暂无新建）"
        case .split: "分地（是否新建未说明）"
        case .twoUnit: "不分地·建两户"
        case .newBuild: "新建独栋"
        }
    }

    var symbolName: String {
        switch self {
        case .splitBuild: "building.2.fill"
        case .splitOnly: "rectangle.split.2x1.fill"
        case .split: "mappin"
        case .twoUnit: "house.and.flag.fill"
        case .newBuild: "house.fill"
        }
    }
}

struct ExtraLink: Codable, Hashable, Sendable {
    let label: String
    let url: URL
}

struct Project: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let address: String
    let city: String
    let lat: Double?
    let lng: Double?
    let status: Status
    let type: ProjectType
    let developer: String?
    let price: Int?
    let records: [String]
    let summary: String
    let caution: String?
    let redfin: URL?
    let extraLinks: [ExtraLink]
    // Only Aro listings have these.
    let sqft: Int?
    let openHouse: String?
    let photo: URL?
    let listingURL: URL?
    /// Found by reading a city's permit system, not curated by hand.
    let autoDiscovered: Bool

    init(
        id: String, address: String, city: String, lat: Double?, lng: Double?,
        status: Status, type: ProjectType, developer: String? = nil, price: Int? = nil,
        records: [String] = [], summary: String = "", caution: String? = nil,
        redfin: URL? = nil, extraLinks: [ExtraLink] = [],
        sqft: Int? = nil, openHouse: String? = nil, photo: URL? = nil, listingURL: URL? = nil,
        autoDiscovered: Bool = false
    ) {
        self.id = id
        self.address = address
        self.city = city
        self.lat = lat
        self.lng = lng
        self.status = status
        self.type = type
        self.developer = developer
        self.price = price
        self.records = records
        self.summary = summary
        self.caution = caution
        self.redfin = redfin
        self.extraLinks = extraLinks
        self.sqft = sqft
        self.openHouse = openHouse
        self.photo = photo
        self.listingURL = listingURL
        self.autoDiscovered = autoDiscovered
    }

    private enum CodingKeys: String, CodingKey {
        case id, address, city, lat, lng, status, type, developer, price
        case records, summary, caution, redfin, extraLinks
        case sqft, openHouse, photo, listingURL, autoDiscovered
    }

    // Optional fields may be null, blank or missing; all become nil / empty.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        address = try c.decode(String.self, forKey: .address)
        city = try c.decode(String.self, forKey: .city)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try c.decodeIfPresent(Double.self, forKey: .lng)
        status = try c.decode(Status.self, forKey: .status)
        type = try c.decode(ProjectType.self, forKey: .type)
        developer = try c.decodeIfPresent(String.self, forKey: .developer)?.nilIfBlank
        price = try c.decodeIfPresent(Int.self, forKey: .price)
        records = try c.decodeIfPresent([String].self, forKey: .records) ?? []
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        caution = try c.decodeIfPresent(String.self, forKey: .caution)?.nilIfBlank
        redfin = try c.decodeIfPresent(String.self, forKey: .redfin)?.nilIfBlank.flatMap(URL.init(string:))
        extraLinks = try c.decodeIfPresent([ExtraLink].self, forKey: .extraLinks) ?? []
        sqft = try c.decodeIfPresent(Int.self, forKey: .sqft)
        openHouse = try c.decodeIfPresent(String.self, forKey: .openHouse)?.nilIfBlank
        photo = try c.decodeIfPresent(String.self, forKey: .photo)?.nilIfBlank.flatMap(URL.init(string:))
        listingURL = try c.decodeIfPresent(String.self, forKey: .listingURL)?.nilIfBlank.flatMap(URL.init(string:))
        autoDiscovered = try c.decodeIfPresent(Bool.self, forKey: .autoDiscovered) ?? false
    }

    /// The same project without coordinates, for ones that must be geocoded from the address instead.
    func withoutCoordinate() -> Project {
        Project(
            id: id, address: address, city: city, lat: nil, lng: nil, status: status, type: type,
            developer: developer, price: price, records: records, summary: summary, caution: caution,
            redfin: redfin, extraLinks: extraLinks, sqft: sqft, openHouse: openHouse, photo: photo,
            listingURL: listingURL, autoDiscovered: autoDiscovered
        )
    }

    /// Coordinates from the data; nil when either is missing (then it is geocoded).
    var jsonCoordinate: CLLocationCoordinate2D? {
        guard let lat, let lng else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    var geocodingQuery: String { "\(address), \(city), CA" }

    var priceTitle: String {
        switch status {
        case .onMarket: "在售价格"
        case .completed: "最后标价"
        default: "挂牌价"
        }
    }

    /// First sentence of the summary, for the tour card.
    var firstSentence: String {
        guard let end = summary.firstIndex(of: "。") else { return summary }
        return String(summary[...end])
    }
}

struct Legend: Codable, Sendable {
    let status: [String: String]
    let type: [String: String]
}

struct Dataset: Codable, Sendable {
    let asOf: String
    let legend: Legend
    let projects: [Project]

    func name(for status: Status) -> String { legend.status[status.rawValue] ?? status.defaultName }
    func name(for type: ProjectType) -> String { legend.type[type.rawValue] ?? type.defaultName }
}

/// Fixed city order (roughly north to south) and Chinese names. Unknown cities go last, in English only.
enum City {
    static let order = [
        "Half Moon Bay", "Redwood City", "Menlo Park", "Portola Valley",
        "Mountain View", "Sunnyvale", "Cupertino", "Santa Clara", "Saratoga", "Campbell", "San Jose",
    ]

    static let chineseNames = [
        "Half Moon Bay": "半月湾",
        "Redwood City": "红木城",
        "Menlo Park": "门洛帕克",
        "Portola Valley": "波托拉谷",
        "Mountain View": "山景城",
        "Sunnyvale": "森尼韦尔",
        "Cupertino": "库比蒂诺",
        "Santa Clara": "圣克拉拉",
        "Saratoga": "萨拉托加",
        "Campbell": "坎贝尔",
        "San Jose": "圣何塞",
    ]

    /// Rough centre and plausible radius (m) of each city, to catch coordinates placed in the wrong one.
    static let referenceAreas: [String: (center: CLLocationCoordinate2D, radius: CLLocationDistance)] = [
        "Half Moon Bay": (CLLocationCoordinate2D(latitude: 37.4636, longitude: -122.4286), 10_000),
        "Redwood City": (CLLocationCoordinate2D(latitude: 37.4852, longitude: -122.2364), 10_000),
        "Menlo Park": (CLLocationCoordinate2D(latitude: 37.4530, longitude: -122.1817), 8_000),
        "Portola Valley": (CLLocationCoordinate2D(latitude: 37.3841, longitude: -122.2352), 8_000),
        "Mountain View": (CLLocationCoordinate2D(latitude: 37.3861, longitude: -122.0839), 8_000),
        "Sunnyvale": (CLLocationCoordinate2D(latitude: 37.3688, longitude: -122.0363), 8_000),
        "Cupertino": (CLLocationCoordinate2D(latitude: 37.3230, longitude: -122.0322), 8_000),
        "Santa Clara": (CLLocationCoordinate2D(latitude: 37.3541, longitude: -121.9552), 8_000),
        "Saratoga": (CLLocationCoordinate2D(latitude: 37.2638, longitude: -122.0230), 8_000),
        "Campbell": (CLLocationCoordinate2D(latitude: 37.2872, longitude: -121.9500), 6_000),
        "San Jose": (CLLocationCoordinate2D(latitude: 37.3382, longitude: -121.8863), 22_000),
    ]

    static func sortIndex(_ city: String) -> Int { order.firstIndex(of: city) ?? order.count }

    static func displayName(_ city: String) -> String {
        guard let zh = chineseNames[city] else { return city }
        return "\(city) \(zh)"
    }
}

extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}

extension Int {
    /// $2,688,000, whatever the system language.
    var usdText: String { Fmt.money(Double(self)) }

    /// 2,715
    var groupedText: String { formatted(.number.locale(Fmt.us)) }
}
