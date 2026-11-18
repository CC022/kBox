import Foundation

/// Filter shared by the list and the map.
///
/// Multi-selects record what is hidden, so everything shows by default and new cities in the data show up too.
struct ProjectFilter: Equatable, Sendable {
    var searchText = ""
    var hiddenStatuses: Set<Status> = []
    var hiddenTypes: Set<ProjectType> = []
    var hiddenCities: Set<String> = []
    /// 只看能买的: on the market or being built.
    var buyableOnly = false
    /// 只看新增: only listings that are new since an earlier launch and not opened yet.
    var onlyNew = false

    /// Any filter besides the search text.
    var hasActiveFilters: Bool {
        !hiddenStatuses.isEmpty || !hiddenTypes.isEmpty || !hiddenCities.isEmpty || buyableOnly || onlyNew
    }

    func matches(_ project: Project, newIDs: Set<String> = []) -> Bool {
        if hiddenStatuses.contains(project.status) { return false }
        if hiddenTypes.contains(project.type) { return false }
        if hiddenCities.contains(project.city) { return false }
        if buyableOnly && !project.status.isBuyable { return false }
        if onlyNew && !newIDs.contains(project.id) { return false }

        let query = Self.normalize(searchText)
        guard !query.isEmpty else { return true }
        let fields = [project.address, project.city, project.developer ?? ""] + project.records
        return fields.contains { Self.normalize($0).contains(query) }
    }

    func apply(to projects: [Project], newIDs: Set<String> = []) -> [Project] {
        projects.filter { matches($0, newIDs: newIDs) }
    }

    mutating func toggle(_ status: Status) { hiddenStatuses.formSymmetricDifference([status]) }
    mutating func toggle(_ type: ProjectType) { hiddenTypes.formSymmetricDifference([type]) }
    mutating func toggle(city: String) { hiddenCities.formSymmetricDifference([city]) }

    mutating func show(only statuses: Set<Status>) {
        hiddenStatuses = Set(Status.allCases).subtracting(statuses)
    }

    mutating func show(only types: Set<ProjectType>) {
        hiddenTypes = Set(ProjectType.allCases).subtracting(types)
    }

    mutating func show(onlyCities cities: Set<String>, among allCities: [String]) {
        hiddenCities = Set(allCities).subtracting(cities)
    }

    mutating func resetFilters() {
        hiddenStatuses = []
        hiddenTypes = []
        hiddenCities = []
        buyableOnly = false
        onlyNew = false
    }

    /// Case, width and diacritics are ignored, and so are spaces and hyphens: "bldg23662" finds "BLDG23-662".
    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !$0.isWhitespace && $0 != "-" }
    }
}
