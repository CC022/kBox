import Foundation
import Testing
@testable import KBoxKit

/// New listings stay highlighted across launches until opened.
struct ListingMemoryTests {
    @Test func firstReadHighlightsNothing() {
        var memory = ListingMemory()
        #expect(memory.update(.aro, currentIDs: ["a", "b", "c"]).isEmpty)
        #expect(memory.sources[.aro]?.knownIDs == ["a", "b", "c"])
    }

    @Test func listingsAddedLaterAreNew() {
        var memory = ListingMemory()
        memory.update(.aro, currentIDs: ["a", "b"])
        #expect(memory.update(.aro, currentIDs: ["a", "b", "c", "d"]) == ["c", "d"])
        // The next launch still shows them: they have not been opened.
        #expect(memory.update(.aro, currentIDs: ["a", "b", "c", "d"]) == ["c", "d"])
    }

    @Test func openingOneStopsHighlightingIt() {
        var memory = ListingMemory()
        memory.update(.aro, currentIDs: ["a"])
        memory.update(.aro, currentIDs: ["a", "b", "c"])
        let first = memory.markViewed("b", in: .aro)
        let again = memory.markViewed("b", in: .aro)
        let neverNew = memory.markViewed("a", in: .aro)
        #expect(first && !again && !neverNew)
        #expect(memory.update(.aro, currentIDs: ["a", "b", "c"]) == ["c"])
    }

    @Test func markAllViewed() {
        var memory = ListingMemory()
        memory.update(.sb9, currentIDs: ["a"])
        memory.update(.sb9, currentIDs: ["a", "b"])
        memory.markAllViewed(in: .sb9)
        #expect(memory.unviewed(.sb9).isEmpty)
    }

    @Test func removedListingsDropOut() {
        var memory = ListingMemory()
        memory.update(.aro, currentIDs: ["a"])
        memory.update(.aro, currentIDs: ["a", "b", "c"])
        #expect(memory.update(.aro, currentIDs: ["a", "c"]) == ["c"])
        // Coming back later does not make it new again: it was seen before.
        #expect(memory.update(.aro, currentIDs: ["a", "b", "c"]) == ["c"])
    }

    @Test func sourcesAreSeparate() {
        var memory = ListingMemory()
        memory.update(.sb9, currentIDs: ["x"])
        memory.update(.aro, currentIDs: ["y"])
        memory.update(.aro, currentIDs: ["y", "z"])
        #expect(memory.unviewed(.aro) == ["z"])
        #expect(memory.unviewed(.sb9).isEmpty)
        #expect(memory.update(.sb9, currentIDs: ["x", "z"]) == ["z"])
    }

    @Test func survivesASaveAndLoad() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "kbox-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var memory = ListingMemory()
        memory.update(.aro, currentIDs: ["a"])
        memory.update(.aro, currentIDs: ["a", "b"])
        let store = JSONFileStore(url: url)
        try store.save(memory)
        #expect(store.load(ListingMemory.self) == memory)
        // Readable keys on disk, not an array of alternating keys and values.
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("\"aro\""))
    }

    @MainActor @Test func storeHighlightsUntilOpened() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "kbox-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let memoryStore = JSONFileStore(url: dir.appending(path: "seen.json"))
        let defaults = try #require(UserDefaults(suiteName: "kbox-test-\(UUID().uuidString)"))

        // A previous launch knew every SB9 project except two.
        let all = try DatasetLoader.loadBundled().projects.map(\.id)
        var earlier = ListingMemory()
        earlier.update(.sb9, currentIDs: Set(all).subtracting(["mv-snow", "cu-tula"]))
        try memoryStore.save(earlier)

        let store = HomesStore(memoryStore: memoryStore, geocodeStore: nil, defaults: defaults)
        #expect(store.newIDs == ["mv-snow", "cu-tula"])
        #expect(store.newListingCount == 2)

        store.select("mv-snow")
        #expect(store.newIDs == ["cu-tula"])
        #expect(store.openedNewIDs == ["mv-snow"])

        // Next launch: only the unopened one is still new.
        let next = HomesStore(memoryStore: memoryStore, geocodeStore: nil, defaults: defaults)
        #expect(next.newIDs == ["cu-tula"])
        next.markAllNewViewed()
        #expect(HomesStore(memoryStore: memoryStore, geocodeStore: nil, defaults: defaults).newIDs.isEmpty)
    }
}
