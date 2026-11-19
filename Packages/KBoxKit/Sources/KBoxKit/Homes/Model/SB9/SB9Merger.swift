import Foundation

/// Merges permit records from the city systems into the hand-curated SB9 snapshot.
///
/// - A snapshot project and a group of records are the same project when they share a record number,
///   or the address is the same lot or the lot an SB9 split created next to it.
/// - Matched projects keep everything curated (summary, links, price, caution, developer); records are added
///   and the status only ever moves forward. On the market / in contract are never overridden.
/// - Records that match nothing become new projects, marked as found automatically.
enum SB9Merger {
    static func merge(snapshot: [Project], records: [PermitRecord]) -> [Project] {
        let live = records.filter { $0.status != nil }
        var projects = snapshot
        var unmatched: [PermitRecord] = []

        for record in live {
            if let index = projects.firstIndex(where: { matches($0, record) }) {
                projects[index] = updated(projects[index], with: [record])
            } else {
                unmatched.append(record)
            }
        }
        projects += groups(of: unmatched).map(newProject(from:))
        return projects
    }

    static func matches(_ project: Project, _ record: PermitRecord) -> Bool {
        guard project.city == record.source.city else { return false }
        if project.records.contains(where: { sameNumber($0, record.number) }) { return true }
        return StreetAddress.isSameOrSplitLot(project.address, record.address)
    }

    /// Records of one lot (or the two lots of one split) together.
    static func groups(of records: [PermitRecord]) -> [[PermitRecord]] {
        var groups: [[PermitRecord]] = []
        for record in records.sorted(by: { ($0.applied ?? .distantPast) < ($1.applied ?? .distantPast) }) {
            if let index = groups.firstIndex(where: { group in
                group[0].source == record.source && group.contains { StreetAddress.isSameOrSplitLot($0.address, record.address) }
            }) {
                groups[index].append(record)
            } else {
                groups.append([record])
            }
        }
        return groups
    }

    static func updated(_ project: Project, with records: [PermitRecord]) -> Project {
        let numbers = project.records + records.map(\.number).filter { number in
            !project.records.contains { sameNumber($0, number) }
        }
        return Project(
            id: project.id, address: project.address, city: project.city, lat: project.lat, lng: project.lng,
            status: advanced(project.status, by: records), type: project.type, developer: project.developer,
            price: project.price, records: numbers, summary: project.summary, caution: project.caution,
            redfin: project.redfin, extraLinks: project.extraLinks, sqft: project.sqft, openHouse: project.openHouse,
            photo: project.photo, listingURL: project.listingURL, autoDiscovered: project.autoDiscovered
        )
    }

    /// The furthest stage any record shows, never going back.
    static func advanced(_ status: Status, by records: [PermitRecord]) -> Status {
        if status == .onMarket || status == .inContract { return status }
        let best = records.compactMap(\.status).max { PermitStatus.progress($0) < PermitStatus.progress($1) }
        guard let best, PermitStatus.progress(best) > PermitStatus.progress(status) else { return status }
        return best
    }

    static func newProject(from group: [PermitRecord]) -> Project {
        let first = group[0]
        // Name the project after the lot it started from (the earliest record).
        let address = StreetAddress.display(first.address)
        let status = advanced(.inReview, by: group)
        let splits = group.contains(where: \.splitsLot)
        let builds = group.contains(where: \.buildsHomes)
        let type: ProjectType = splits && builds ? .splitBuild : splits ? .splitOnly : builds ? .twoUnit : .split
        return Project(
            id: "auto-" + slug(first.source.city) + "-" + slug(StreetAddress.normalized(first.address)),
            address: address,
            city: first.source.city,
            lat: nil, lng: nil,
            status: status,
            type: type,
            records: group.sorted { ($0.applied ?? .distantPast) < ($1.applied ?? .distantPast) }.map(\.number),
            summary: summary(for: group, status: status, splits: splits, builds: builds),
            autoDiscovered: true
        )
    }

    /// Written from the record types and dates only.
    static func summary(for group: [PermitRecord], status: Status, splits: Bool, builds: Bool) -> String {
        let city = City.chineseNames[group[0].source.city] ?? group[0].source.city
        let what = splits && builds ? "分地并新建" : splits ? "分地" : builds ? "新建住宅" : "SB9 申请"
        var text = "自动发现：\(city)的 SB9 \(what)项目，共 \(group.count) 条公开许可记录。"
        let dated = group.compactMap { record in (record.issued ?? record.applied).map { (record, $0) } }
        if let (record, date) = dated.max(by: { $0.1 < $1.1 }) {
            let month = date.formatted(.iso8601.year().month())
            let verb = record.issued != nil ? "签发" : "提交"
            text += "最近一条：\(month) \(verb)的\(record.kind == .building ? "建筑许可" : "规划申请")（\(record.typeLabel)）。"
        }
        return text + "详情以市政府记录为准。"
    }

    /// "PL-6174" and "pl 6174" are the same; Accela adds spaces in some places.
    static func sameNumber(_ a: String, _ b: String) -> Bool {
        let key: (String) -> String = { $0.uppercased().filter { $0.isLetter || $0.isNumber } }
        return key(a) == key(b)
    }

    private static func slug(_ text: String) -> String {
        text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce(into: "") { result, c in
            if c != "-" || result.last != "-" { result.append(c) }
        }.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}
