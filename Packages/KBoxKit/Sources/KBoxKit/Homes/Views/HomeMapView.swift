import MapKit
import SwiftUI

/// The 3D map: pins, lot circles, labels, the push-in animation, the tour card and the new-listings banner.
struct HomeMapView: View {
    @Bindable var store: HomesStore

    var body: some View {
        let labeledIDs = store.labeledIDs
        let newIDs = store.newIDs

        // No rotation: the map is always north up. Pan, zoom and tilt work as usual.
        Map(position: $store.position, interactionModes: [.pan, .zoom, .pitch], selection: selection) {
            ForEach(store.mapItems) { item in
                // The lot, so it is clear in 3D which piece of land the project is on.
                MapCircle(center: item.coordinate, radius: 25)
                    .foregroundStyle(item.project.status.color.opacity(0.28))
                    .stroke(item.project.status.color.opacity(0.9), lineWidth: 1.5)

                Annotation(item.project.address, coordinate: item.coordinate, anchor: .center) {
                    ProjectPin(
                        project: item.project,
                        statusName: store.name(for: item.project.status),
                        isSelected: item.id == store.selectedID,
                        isNew: newIDs.contains(item.id),
                        showsLabel: labeledIDs.contains(item.id)
                    )
                }
                .annotationTitles(.hidden)
                .tag(item.id)
            }
        }
        .mapStyle(store.mapStyle.style)
        .mapControls {
            MapPitchToggle()
            MapScaleView()
            #if os(macOS)
            MapZoomStepper()
            #endif
        }
        .mapCameraKeyframeAnimator(trigger: store.pushInTrigger) { initialCamera in
            // 3D push-in: north up, about 8 s, tilting to 65° while closing in from 600 m to 300 m.
            let center = store.pushInCenter ?? initialCamera.centerCoordinate
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(center, duration: 1.5)
                LinearKeyframe(center, duration: 6.5)
            }
            KeyframeTrack(\MapCamera.heading) {
                CubicKeyframe(HomesStore.northHeading, duration: 1.5)
                LinearKeyframe(HomesStore.northHeading, duration: 6.5)
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(50, duration: 1.5)
                CubicKeyframe(65, duration: 6.5)
            }
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(600, duration: 1.5)
                CubicKeyframe(300, duration: 6.5)
            }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            store.cameraChanged(context.camera)
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            store.cameraSettled(context.camera)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6).onChanged { _ in store.userInteractedWithMap() }
        )
        .overlay(alignment: .top) {
            if !newIDs.isEmpty && !store.tour.isActive {
                NewListingsBanner(store: store)
                    .padding(.top, 12)
                    .padding(.horizontal, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if store.tour.isActive {
                TourCard(store: store)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.tour.isActive)
        .animation(.snappy, value: newIDs.isEmpty)
    }

    private var selection: Binding<String?> {
        Binding(get: { store.selectedID }, set: { store.select($0) })
    }
}

extension View {
    /// Map style, 全景（⌘0）, 巡览（⌘T）, 刷新 Aro（⌘R）, 关于数据, and ⌘1 / ⌘2 for the data switch.
    func homesToolbar(store: HomesStore) -> some View {
        modifier(HomesToolbar(store: store))
    }
}

private struct HomesToolbar: ViewModifier {
    @Bindable var store: HomesStore

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Picker("地图样式", selection: $store.mapStyle) {
                        ForEach(MapStyleOption.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .help("切换地图样式")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        store.showOverview()
                    } label: {
                        Label("全景", systemImage: "globe.americas.fill")
                    }
                    .help("回到全景（⌘0）")
                    .keyboardShortcut("0")

                    Menu {
                        Picker("巡览顺序", selection: tourOrder) {
                            ForEach(TourOrder.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                        if !store.newIDs.isEmpty {
                            Button("只巡览新增的") { store.startTour(onlyNew: true) }
                        }
                    } label: {
                        Label(store.tour.isActive ? "结束巡览" : "巡览", systemImage: store.tour.isActive ? "stop.fill" : "play.fill")
                    } primaryAction: {
                        store.tour.isActive ? store.stopTour() : store.startTour()
                    }
                    .help("按当前筛选结果依次飞过每个项目（⌘T）")
                    .keyboardShortcut("t")
                    .disabled(store.mapItems.isEmpty)

                    if store.source == .aro {
                        Button {
                            Task { await store.loadAro() }
                        } label: {
                            if store.isRefreshingAro {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                        }
                        .help("重新抓取 aro.homes（⌘R）")
                        .keyboardShortcut("r")
                        .disabled(store.isRefreshingAro)
                    }

                    Button {
                        store.showingAbout = true
                    } label: {
                        Label("关于数据", systemImage: "info.circle")
                    }
                    .help("数据来源和说明")
                }
            }
            // ⌘1 / ⌘2 switch the data set; invisible buttons so the shortcuts only exist while this tool shows.
            .background {
                Group {
                    Button("SB9") { store.switchSource(.sb9) }.keyboardShortcut("1")
                    Button("Aro") { store.switchSource(.aro) }.keyboardShortcut("2")
                }
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .sheet(isPresented: $store.showingAbout) {
                HomesAboutView(store: store)
            }
    }

    private var tourOrder: Binding<TourOrder> {
        Binding(get: { store.tour.order }, set: { store.setTourOrder($0) })
    }
}
