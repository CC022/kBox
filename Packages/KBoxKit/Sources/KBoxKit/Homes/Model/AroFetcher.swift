import Foundation

/// Where the Aro listings came from.
enum AroOrigin: Equatable, Sendable {
    /// Just fetched from aro.homes.
    case live(Date)
    /// The site could not be read; the listings from the last successful fetch.
    case cached(Date)
    /// Never fetched successfully; the snapshot bundled with the app.
    case bundled(Date)

    var isLive: Bool {
        if case .live = self { true } else { false }
    }

    var description: String {
        switch self {
        case .live(let date):
            "实时 · \(date.formatted(date: .omitted, time: .shortened)) 更新"
        case .cached(let date):
            "离线 · 上次缓存（\(date.formatted(.dateTime.month(.defaultDigits).day().hour().minute()))）"
        case .bundled(let date):
            "离线 · 内置快照（\(date.formatted(.iso8601.year().month().day()))）"
        }
    }
}

struct AroResult: Sendable {
    let homes: [AroHome]
    let origin: AroOrigin
    /// Why the live fetch failed, when the cache or snapshot was used.
    let liveError: String?
}

/// Fetches aro.homes: live, else the last good fetch, else the bundled snapshot.
/// Only parsed listing fields (`AroSnapshot`) are kept; the pages themselves are never written anywhere.
enum AroFetcher {
    static let cache = JSONFileStore.appSupport("homes-aro-cache.json")

    @concurrent
    static func load(cache: JSONFileStore = cache, bundle: Bundle = .module) async -> AroResult {
        let liveError: String
        do {
            let snapshot = try await fetchLive()
            try? cache.save(snapshot)
            return AroResult(homes: snapshot.homes, origin: .live(snapshot.fetchedAt), liveError: nil)
        } catch {
            liveError = error.localizedDescription
        }

        if let cached = cache.load(AroSnapshot.self), !cached.homes.isEmpty {
            return AroResult(homes: cached.homes, origin: .cached(cached.fetchedAt), liveError: liveError)
        }
        let bundled = bundledSnapshot(in: bundle)
        return AroResult(homes: bundled?.homes ?? [], origin: .bundled(bundled?.fetchedAt ?? .distantPast), liveError: liveError)
    }

    @concurrent
    static func fetchLive() async throws -> AroSnapshot {
        async let buy = download("buy-an-aro-home")
        async let ourHomes = download("our-homes")
        let homes = try AroParser.parse(buyHTML: try await buy, ourHomesHTML: try await ourHomes)
        return AroSnapshot(fetchedAt: .now, homes: homes)
    }

    static func bundledSnapshot(in bundle: Bundle = .module) -> AroSnapshot? {
        guard let url = DatasetLoader.resourceURL("aro-snapshot", in: bundle) else { return nil }
        return JSONFileStore(url: url).load(AroSnapshot.self)
    }

    private static func download(_ page: String) async throws -> String {
        var request = URLRequest(url: AroParser.baseURL.appending(path: page), timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw AroError.badResponse(http.statusCode)
        }
        return String(decoding: data, as: UTF8.self)
    }
}
