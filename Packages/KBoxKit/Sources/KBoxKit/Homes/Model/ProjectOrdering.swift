import Foundation

enum TourOrder: String, CaseIterable, Identifiable, Sendable {
    case byCity
    case buyableFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .byCity: "按城市"
        case .buyableFirst: "在售 / 施工中优先"
        }
    }
}

struct CityGroup: Identifiable, Sendable {
    let city: String
    let projects: [Project]
    var id: String { city }
}

enum ProjectOrdering {
    /// Within a city: new listings first, then by status (on the market first), then by address.
    static func listOrder(_ a: Project, _ b: Project, newIDs: Set<String> = []) -> Bool {
        let (newA, newB) = (newIDs.contains(a.id), newIDs.contains(b.id))
        if newA != newB { return newA }
        if a.status.priority != b.status.priority { return a.status.priority < b.status.priority }
        return a.address.localizedStandardCompare(b.address) == .orderedAscending
    }

    /// Grouped in the fixed city order; cities with nothing in them are left out.
    static func groupedByCity(_ projects: [Project], newIDs: Set<String> = []) -> [CityGroup] {
        Dictionary(grouping: projects, by: \.city)
            .map { CityGroup(city: $0.key, projects: $0.value.sorted { listOrder($0, $1, newIDs: newIDs) }) }
            .sorted {
                let (ia, ib) = (City.sortIndex($0.city), City.sortIndex($1.city))
                return ia != ib ? ia < ib : $0.city < $1.city
            }
    }

    /// Tour order. Within a city the camera goes west to east instead of jumping back and forth.
    static func tour(_ projects: [Project], order: TourOrder) -> [Project] {
        projects.sorted { a, b in
            if order == .buyableFirst {
                let (ra, rb) = (buyableRank(a), buyableRank(b))
                if ra != rb { return ra < rb }
            }
            let (ca, cb) = (City.sortIndex(a.city), City.sortIndex(b.city))
            if ca != cb { return ca < cb }
            if a.city != b.city { return a.city < b.city }
            return (a.lng ?? .infinity) < (b.lng ?? .infinity)
        }
    }

    private static func buyableRank(_ project: Project) -> Int {
        project.status.isBuyable ? project.status.priority : Status.allCases.count
    }
}
