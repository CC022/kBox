import Foundation

/// Which listings have been seen before, per data source, so new ones can be highlighted.
///
/// Every time a data set is read, the listings in it are remembered. Ones that were not there before stay
/// highlighted — across launches — until they are opened or everything is marked as seen.
/// Kept in ~/Library/Application Support/kBox/homes-seen.json, on this device only.
struct ListingMemory: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        /// Every listing id ever read for this source.
        var knownIDs: Set<String> = []
        /// New since an earlier read and not opened yet.
        var unviewedIDs: Set<String> = []
    }

    var sources: [DataSource: Entry] = [:]

    func unviewed(_ source: DataSource) -> Set<String> {
        sources[source]?.unviewedIDs ?? []
    }

    /// Records the listings read now and returns the ones to highlight.
    /// The very first read only learns what exists, so nothing lights up on first use.
    @discardableResult
    mutating func update(_ source: DataSource, currentIDs: Set<String>) -> Set<String> {
        guard var entry = sources[source] else {
            sources[source] = Entry(knownIDs: currentIDs)
            return []
        }
        let added = currentIDs.subtracting(entry.knownIDs)
        entry.unviewedIDs = entry.unviewedIDs.union(added).intersection(currentIDs)
        entry.knownIDs.formUnion(currentIDs)
        sources[source] = entry
        return entry.unviewedIDs
    }

    /// Only learns the listings (nothing is highlighted), e.g. on the first read of a fresh install.
    mutating func learn(_ source: DataSource, currentIDs: Set<String>) {
        sources[source, default: Entry()].knownIDs.formUnion(currentIDs)
    }

    /// Returns whether anything changed.
    @discardableResult
    mutating func markViewed(_ id: String, in source: DataSource) -> Bool {
        sources[source]?.unviewedIDs.remove(id) != nil
    }

    mutating func markAllViewed(in source: DataSource) {
        sources[source]?.unviewedIDs = []
    }
}
