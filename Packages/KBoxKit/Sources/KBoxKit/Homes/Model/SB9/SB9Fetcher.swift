import Foundation

/// How fresh one city's SB9 data is.
struct CitySourceStatus: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// Just read from the city's system.
        case live(Date)
        /// The system could not be read; the records from the last good read.
        case cached(Date)
        /// Nothing automatic (Mountain View), or never read successfully: the bundled snapshot only.
        case snapshot
    }

    let source: PermitSource
    let state: State
    /// SB9 records read.
    let recordCount: Int
    /// Why the live read failed, if it did.
    let error: String?

    var symbol: String {
        switch state {
        case .live: error == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        case .cached: "exclamationmark.triangle.fill"
        case .snapshot: isManual ? "hand.raised.fill" : "exclamationmark.triangle.fill"
        }
    }

    /// Kept by hand in the snapshot (no automatic reading for this city).
    var isManual: Bool { !PermitSource.automatic.contains(source) }

    var summary: String {
        switch state {
        case .live(let date): "实时 · \(date.formatted(date: .omitted, time: .shortened)) · \(recordCount) 条"
        case .cached(let date): "离线 · 上次读取（\(date.formatted(.dateTime.month(.defaultDigits).day().hour().minute()))）· \(recordCount) 条"
        case .snapshot: isManual ? "手动维护（快照）" : "读取失败，只用快照"
        }
    }
}

/// Last good read of each city, on this device only: ~/Library/Application Support/kBox/homes-sb9-cache.json.
struct SB9Cache: Codable, Sendable {
    struct Entry: Codable, Sendable {
        var fetchedAt: Date
        var records: [PermitRecord]
    }
    var cities: [PermitSource: Entry] = [:]
}

struct SB9Result: Sendable {
    let projects: [Project]
    let statuses: [CitySourceStatus]
    /// The records actually merged, for the debug report.
    let records: [PermitRecord]
}

/// Reads every automatic city at the same time (a failure in one does not affect the others),
/// falls back to that city's cache, and merges the records into the snapshot.
enum SB9Fetcher {
    static let cache = JSONFileStore.appSupport("homes-sb9-cache.json")

    /// - fetch: reads one city; replaced in tests.
    @concurrent
    static func load(
        snapshot: [Project], cache: JSONFileStore = cache,
        fetch: @escaping @Sendable (PermitSource) async throws -> [PermitRecord] = fetch
    ) async -> SB9Result {
        var stored = cache.load(SB9Cache.self) ?? SB9Cache()
        let results = await withTaskGroup(of: (PermitSource, Result<[PermitRecord], Error>).self) { group in
            for source in PermitSource.automatic {
                group.addTask {
                    do { return (source, .success(try await fetch(source))) } catch { return (source, .failure(error)) }
                }
            }
            var all: [(PermitSource, Result<[PermitRecord], Error>)] = []
            for await result in group { all.append(result) }
            return all
        }

        var records: [PermitRecord] = []
        var statuses: [CitySourceStatus] = []
        for (source, result) in results {
            switch result {
            case .success(let fetched):
                let now = Date.now
                stored.cities[source] = SB9Cache.Entry(fetchedAt: now, records: fetched)
                records += fetched
                statuses.append(CitySourceStatus(source: source, state: .live(now), recordCount: fetched.count, error: nil))
            case .failure(let error):
                if let entry = stored.cities[source] {
                    records += entry.records
                    statuses.append(CitySourceStatus(source: source, state: .cached(entry.fetchedAt),
                                                     recordCount: entry.records.count, error: error.localizedDescription))
                } else {
                    statuses.append(CitySourceStatus(source: source, state: .snapshot, recordCount: 0,
                                                     error: error.localizedDescription))
                }
            }
        }
        for source in PermitSource.allCases where !PermitSource.automatic.contains(source) {
            statuses.append(CitySourceStatus(source: source, state: .snapshot, recordCount: 0, error: nil))
        }
        try? cache.save(stored)

        let order = PermitSource.allCases
        statuses.sort { order.firstIndex(of: $0.source)! < order.firstIndex(of: $1.source)! }
        return SB9Result(projects: SB9Merger.merge(snapshot: snapshot, records: records), statuses: statuses, records: records)
    }

    static func fetch(_ source: PermitSource) async throws -> [PermitRecord] {
        switch source {
        case .sanJose: try await SanJosePermits.fetch()
        case .cupertino: try await AccelaPermits.cupertino.fetch()
        case .sunnyvale: try await EnerGovPermits.fetch()
        case .santaClara, .mountainView: []
        }
    }
}
