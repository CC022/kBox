import SwiftUI

#if os(macOS)
/// macOS: list on the left, map in the middle, the selected project on the right; draggable dividers.
struct HomesView: View {
    @Bindable var store: HomesStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HSplitView {
            HomeListView(store: store)
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 440, maxHeight: .infinity)
            HomeMapView(store: store)
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            if let project = store.selectedProject, !store.tour.isActive {
                HomeDetailView(store: store, project: project)
                    .frame(minWidth: 320, idealWidth: 380, maxWidth: 520, maxHeight: .infinity)
            }
        }
        .searchable(text: $store.filter.searchText, placement: .toolbar, prompt: store.source.searchPrompt)
        .homesToolbar(store: store)
        .onChange(of: reduceMotion, initial: true) { store.reduceMotion = reduceMotion }
        .navigationTitle(Tool.homes.title)
        .navigationSubtitle(subtitle)
    }

    private var subtitle: String {
        let new = store.newIDs.count
        return "\(store.source.listTitle) · 地图上 \(store.mapItems.count) 个" + (new > 0 ? " · 新增 \(new)" : "")
    }
}
#endif

/// iPadOS detail column: the map, with the selected project in an inspector.
struct HomeMapPane: View {
    @Bindable var store: HomesStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HomeMapView(store: store)
            .inspector(isPresented: inspectorPresented) {
                Group {
                    if let project = store.selectedProject {
                        HomeDetailView(store: store, project: project)
                    }
                }
                .inspectorColumnWidth(min: 320, ideal: 380, max: 520)
            }
            .homesToolbar(store: store)
            .onChange(of: reduceMotion, initial: true) { store.reduceMotion = reduceMotion }
            #if os(iOS)
            .navigationTitle(Tool.homes.title)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }

    /// Open while a project is selected, except during a tour (the tour card shows it).
    private var inspectorPresented: Binding<Bool> {
        Binding(
            get: { store.selectedProject != nil && !store.tour.isActive },
            set: { if !$0 { store.select(nil) } }
        )
    }
}
