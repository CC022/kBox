import MapKit
import Observation
import SwiftUI

enum MapStyleOption: String, CaseIterable, Identifiable {
    case standard3D
    case hybrid3D
    case flat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard3D: "3D 标准"
        case .hybrid3D: "3D 卫星"
        case .flat: "平面"
        }
    }

    /// The 3D styles can be rotated with a two-finger twist; the flat map stays north up.
    var allowsRotation: Bool { self != .flat }

    var style: MapStyle {
        switch self {
        case .standard3D: .standard(elevation: .realistic, pointsOfInterest: .excludingAll)
        case .hybrid3D: .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
        case .flat: .standard(elevation: .flat, pointsOfInterest: .excludingAll)
        }
    }
}

/// A pin: the project and the coordinate it ends up with (from the data or geocoded).
struct MapItem: Identifiable {
    let project: Project
    let coordinate: CLLocationCoordinate2D
    var id: String { project.id }
}

struct TourState: Equatable, Sendable {
    var isActive = false
    var isPaused = false
    var order: TourOrder = .byCity
    var stops: [String] = []
    var index = 0
}

/// All state of the homes map: both data sets, filter, selection, camera, tour and which listings are new.
@MainActor @Observable
public final class HomesStore {
    enum LoadState {
        case loading
        case loaded(Dataset)
        case failed(String)
    }

    /// North up. Every flight (focus, tour, push-in, overview) ends north up; in the 3D styles the user may
    /// rotate in between, and the compass or 朝北 (⇧⌘N) turns it back.
    static let northHeading: CLLocationDirection = 0

    /// Within 1° of north, either side of 360.
    static func isNorthUp(_ heading: CLLocationDirection) -> Bool {
        let h = heading.truncatingRemainder(dividingBy: 360)
        let normalized = h < 0 ? h + 360 : h
        return min(normalized, 360 - normalized) <= 1
    }

    /// Until data is in: the whole South Bay, tilted 45°.
    static let defaultOverviewCamera = MapCamera(
        centerCoordinate: CLLocationCoordinate2D(latitude: 37.333, longitude: -122.035),
        distance: 32_000, heading: northHeading, pitch: 45
    )

    private static let sourceKey = "homesSource"

    /// Which data set is shown; remembered across launches.
    private(set) var source: DataSource
    private(set) var sb9State: LoadState = .loading
    private(set) var aroState: LoadState = .loading
    private(set) var aroOrigin: AroOrigin?
    /// Why the live fetch failed, while the cache or snapshot is shown.
    private(set) var aroLiveError: String?
    private(set) var isRefreshingAro = false
    /// How fresh each city's SB9 data is.
    private(set) var sb9Statuses: [CitySourceStatus] = []
    private(set) var isRefreshingSB9 = false
    /// The bundled, hand-curated SB9 data that city records are merged into.
    @ObservationIgnored private var sb9Snapshot: Dataset?
    /// No SB9 listings had been seen before this launch, so the first merged read only records them.
    @ObservationIgnored private var sb9FirstRead = false
    /// The records merged by the last SB9 read, for the debug report.
    @ObservationIgnored private(set) var lastSB9Records: [PermitRecord] = []
    var filter = ProjectFilter() {
        didSet { dropSelectionIfHidden() }
    }
    var selectedID: String? {
        didSet { if let selectedID, selectedID != oldValue { markViewed(selectedID) } }
    }
    var position: MapCameraPosition = .camera(HomesStore.defaultOverviewCamera)
    var mapStyle: MapStyleOption = .standard3D {
        didSet { if !mapStyle.allowsRotation { resetToNorth() } }
    }
    var showingAbout = false
    var reduceMotion = false

    /// Camera distance when it last came to rest; decides whether address labels show.
    private(set) var cameraDistance = HomesStore.defaultOverviewCamera.distance
    /// Whether the camera came to rest turned away from north; enables 朝北.
    private(set) var isRotated = false
    /// The camera as it moves. Not observed; only used to freeze the camera when a tour pauses.
    @ObservationIgnored private(set) var liveCamera: MapCamera?
    @ObservationIgnored private var twist = TwistGate()
    @ObservationIgnored private var twistStartHeading: CLLocationDirection = 0

    private(set) var pushInTrigger = 0
    private(set) var pushInCenter: CLLocationCoordinate2D?

    var tour = TourState()
    @ObservationIgnored var tourTask: Task<Void, Never>?

    /// Which listings were seen before and which new ones are still unopened.
    private(set) var memory: ListingMemory
    /// New listings opened this session, so an open detail keeps its 新上线 tag after it stops being new.
    private(set) var openedNewIDs: Set<String> = []
    /// Off when debug options fake new listings, so the real record is left alone.
    @ObservationIgnored private var persistsMemory = true

    /// Geocoded coordinates by "address, city, CA", kept on disk so they are looked up once.
    private var geocodedCoordinates: [String: CLLocationCoordinate2D]

    @ObservationIgnored private let memoryStore: JSONFileStore?
    @ObservationIgnored private let geocodeStore: JSONFileStore?
    @ObservationIgnored private let defaults: UserDefaults

    public convenience init() {
        self.init(
            memoryStore: .appSupport("homes-seen.json"),
            geocodeStore: .appSupport("homes-geocode.json"),
            defaults: .standard
        )
    }

    init(memoryStore: JSONFileStore?, geocodeStore: JSONFileStore?, defaults: UserDefaults) {
        self.memoryStore = memoryStore
        self.geocodeStore = geocodeStore
        self.defaults = defaults
        source = defaults.string(forKey: Self.sourceKey).flatMap(DataSource.init) ?? .sb9
        let memory = memoryStore?.load(ListingMemory.self) ?? ListingMemory()
        self.memory = memory
        sb9FirstRead = memory.sources[.sb9] == nil
        let saved = geocodeStore?.load([String: [Double]].self) ?? [:]
        geocodedCoordinates = saved.compactMapValues { pair in
            pair.count == 2 ? CLLocationCoordinate2D(latitude: pair[0], longitude: pair[1]) : nil
        }
        loadSB9()
        if source == .sb9 {
            position = .camera(overviewCamera)
            cameraDistance = overviewCamera.distance
        }
    }

    // MARK: - Data

    var loadState: LoadState {
        switch source {
        case .sb9: sb9State
        case .aro: aroState
        }
    }

    var dataset: Dataset? {
        if case .loaded(let dataset) = loadState { dataset } else { nil }
    }

    var projects: [Project] { dataset?.projects ?? [] }

    /// Statuses and types that occur in the current data; the filter lists only these.
    var availableStatuses: [Status] {
        Status.allCases.filter { status in projects.contains { $0.status == status } }
    }

    var availableTypes: [ProjectType] {
        ProjectType.allCases.filter { type in projects.contains { $0.type == type } }
    }

    /// Overview that fits every project of the current data.
    var overviewCamera: MapCamera {
        OverviewCamera.fitting(projects.compactMap(coordinate(for:))) ?? Self.defaultOverviewCamera
    }

    var allCities: [String] {
        ProjectOrdering.groupedByCity(projects).map(\.city)
    }

    /// New, unopened listings of the current data.
    var newIDs: Set<String> { memory.unviewed(source) }

    /// New, unopened listings of both data sets, for the sidebar badge.
    public var newListingCount: Int {
        DataSource.allCases.reduce(0) { $0 + memory.unviewed($1).count }
    }

    var filteredProjects: [Project] { filter.apply(to: projects, newIDs: newIDs) }

    var cityGroups: [CityGroup] { ProjectOrdering.groupedByCity(filteredProjects, newIDs: newIDs) }

    var mapItems: [MapItem] {
        filteredProjects.compactMap { project in
            coordinate(for: project).map { MapItem(project: project, coordinate: $0) }
        }
    }

    var selectedProject: Project? {
        guard let selectedID else { return nil }
        return projects.first { $0.id == selectedID }
    }

    var labeledIDs: Set<String> {
        let items = mapItems.map {
            LabelLayout.Item(id: $0.id, coordinate: $0.coordinate, priority: $0.project.status.priority)
        }
        return LabelLayout.labeledIDs(for: items, cameraDistance: cameraDistance, selectedID: selectedID)
    }

    func name(for status: Status) -> String { dataset?.name(for: status) ?? status.defaultName }
    func name(for type: ProjectType) -> String { dataset?.name(for: type) ?? type.defaultName }

    /// The bundled snapshot, shown right away; `refreshSB9()` then merges in what the cities publish.
    func loadSB9() {
        do {
            let dataset = try DatasetLoader.loadBundled()
            sb9Snapshot = dataset
            sb9State = .loaded(dataset)
            remember(.sb9, dataset.projects)
        } catch {
            sb9State = .failed(error.localizedDescription)
        }
    }

    /// Reads the city permit systems and merges them into the snapshot (each city: live → its cache → snapshot).
    func refreshSB9() async {
        guard !isRefreshingSB9, let snapshot = sb9Snapshot else { return }
        isRefreshingSB9 = true
        defer { isRefreshingSB9 = false }

        let result = await SB9Fetcher.load(snapshot: snapshot.projects)
        lastSB9Records = result.records
        sb9Statuses = result.statuses
        sb9State = .loaded(Dataset(asOf: snapshot.asOf, legend: snapshot.legend, projects: result.projects))
        if sb9FirstRead {
            memory.learn(.sb9, currentIDs: Set(result.projects.map(\.id)))
            sb9FirstRead = false
            saveMemory()
        } else {
            remember(.sb9, result.projects)
        }
        if source == .sb9, let selectedID, !result.projects.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
        await geocodeMissingCoordinates(in: result.projects)
    }

    /// At launch: geocode what SB9 lacks while Aro is fetched in the background.
    /// At launch: read Aro and the SB9 cities at the same time.
    public func start() async {
        async let aro: Void = loadAro()
        async let sb9: Void = refreshSB9()
        _ = await (aro, sb9)
    }

    /// ⌘R: read the current data set again.
    func refreshCurrentSource() async {
        switch source {
        case .sb9: await refreshSB9()
        case .aro: await loadAro()
        }
    }

    var isRefreshingCurrentSource: Bool {
        source == .sb9 ? isRefreshingSB9 : isRefreshingAro
    }

    /// Reads aro.homes (live → cache → snapshot). Homes with suspicious coordinates are geocoded instead.
    func loadAro() async {
        guard !isRefreshingAro else { return }
        isRefreshingAro = true
        defer { isRefreshingAro = false }

        let isFirstLoad = aroOrigin == nil
        let result = await AroFetcher.load()
        aroOrigin = result.origin
        aroLiveError = result.liveError
        guard !result.homes.isEmpty else {
            aroState = .failed(result.liveError ?? AroError.layoutChanged.localizedDescription)
            return
        }

        let parsed = result.homes.map(\.project)
        let suspicious = AroParser.suspiciousIDs(parsed)
        let projects = parsed.map { suspicious.contains($0.id) ? $0.withoutCoordinate() : $0 }
        aroState = .loaded(Dataset(asOf: result.origin.description, legend: AroParser.legend, projects: projects))
        remember(.aro, projects)
        if source == .aro, let selectedID, !projects.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }

        await geocodeMissingCoordinates(in: projects)
        if isFirstLoad, source == .aro, selectedID == nil, !tour.isActive {
            move(to: overviewCamera, duration: 2)
        }
    }

    func reloadCurrentSource() {
        switch source {
        case .sb9:
            loadSB9()
            Task { await refreshSB9() }
        case .aro: Task { await loadAro() }
        }
    }

    /// Stops the tour, clears selection and filters (keeps the search text), flies to the new overview.
    func switchSource(_ newSource: DataSource, persist: Bool = true) {
        guard newSource != source else { return }
        stopTour()
        selectedID = nil
        filter.resetFilters()
        source = newSource
        if persist {
            defaults.set(newSource.rawValue, forKey: Self.sourceKey)
        }
        if dataset != nil {
            move(to: overviewCamera, duration: 2)
        }
    }

    func coordinate(for project: Project) -> CLLocationCoordinate2D? {
        project.jsonCoordinate ?? geocodedCoordinates[project.geocodingQuery]
    }

    func geocodeMissingCoordinates(in projects: [Project]) async {
        for project in projects where project.jsonCoordinate == nil {
            let query = project.geocodingQuery
            guard geocodedCoordinates[query] == nil else { continue }
            if let coordinate = await Geocoder.coordinate(for: query) {
                geocodedCoordinates[query] = coordinate
                try? geocodeStore?.save(geocodedCoordinates.mapValues { [$0.latitude, $0.longitude] })
            }
        }
    }

    // MARK: - New listings

    func isNew(_ id: String) -> Bool { newIDs.contains(id) }

    func markAllNewViewed() {
        memory.markAllViewed(in: source)
        filter.onlyNew = false
        saveMemory()
    }

    private func remember(_ source: DataSource, _ projects: [Project]) {
        memory.update(source, currentIDs: Set(projects.map(\.id)))
        saveMemory()
    }

    private func markViewed(_ id: String) {
        if memory.markViewed(id, in: source) {
            openedNewIDs.insert(id)
            if newIDs.isEmpty { filter.onlyNew = false }
            saveMemory()
        }
    }

    private func saveMemory() {
        guard persistsMemory else { return }
        try? memoryStore?.save(memory)
    }

    // MARK: - Selection and camera

    /// A project picked in the list or on the map: stop any tour and fly there.
    func select(_ id: String?) {
        guard id != selectedID else { return }
        stopTour()
        selectedID = id
        if let project = selectedProject {
            focus(on: project)
        }
    }

    func focus(on project: Project) {
        guard let coordinate = coordinate(for: project) else { return }
        move(to: MapCamera(centerCoordinate: coordinate, distance: 350, heading: Self.northHeading, pitch: 60), duration: 1.6)
    }

    func showOverview() {
        stopTour()
        move(to: overviewCamera, duration: 2)
    }

    func move(to camera: MapCamera, duration: Double) {
        if reduceMotion {
            position = .camera(camera)
        } else {
            withAnimation(.easeInOut(duration: duration)) {
                position = .camera(camera)
            }
        }
    }

    /// Pushes in on the selected project, north up; with Reduce Motion it cuts straight to the end.
    func pushInSelected() {
        guard let project = selectedProject, let coordinate = coordinate(for: project) else { return }
        stopTour()
        if reduceMotion {
            position = .camera(MapCamera(centerCoordinate: coordinate, distance: 300, heading: Self.northHeading, pitch: 65))
        } else {
            pushInCenter = coordinate
            pushInTrigger += 1
        }
    }

    func cameraChanged(_ camera: MapCamera) {
        liveCamera = camera
    }

    func cameraSettled(_ camera: MapCamera) {
        liveCamera = camera
        if abs(camera.distance - cameraDistance) > 1 {
            cameraDistance = camera.distance
        }
        twistLog.debug("settled heading \(camera.heading)")
        let rotated = !Self.isNorthUp(camera.heading)
        if rotated != isRotated {
            isRotated = rotated
        }
    }

    // MARK: - Two-finger rotation

    /// Fingers twisted by `degrees` (clockwise positive) since the gesture began. Turns the map only once
    /// `TwistGate` says this is a rotation and not a zoom.
    func twistChanged(degrees: Double) {
        guard mapStyle.allowsRotation else { return }
        let wasRotating = twist.isRotating
        guard let turned = twist.twistChanged(degrees: degrees), let camera = liveCamera else { return }
        if !wasRotating {
            twistStartHeading = camera.heading
            pauseTour(freezingCamera: false)
        }
        // Fingers turning clockwise turn the map clockwise, so the top of the screen points further west.
        position = .camera(MapCamera(
            centerCoordinate: camera.centerCoordinate,
            distance: camera.distance,
            heading: twistStartHeading - turned,
            pitch: camera.pitch
        ))
    }

    func pinchChanged(scale: Double) {
        twist.zoomChanged(scale: scale)
    }

    func twistEnded() {
        twist.reset()
    }

    func pinchEnded() {
        if !twist.isRotating {
            twist.reset()
        }
    }

    /// Turns the map back to north up where it is, keeping center, distance and tilt.
    func resetToNorth() {
        guard let camera = liveCamera, !Self.isNorthUp(camera.heading) else { return }
        move(to: MapCamera(
            centerCoordinate: camera.centerCoordinate,
            distance: camera.distance,
            heading: Self.northHeading,
            pitch: camera.pitch
        ), duration: 0.6)
    }

    /// Dragging the map pauses a tour and hands the camera to the user.
    func userInteractedWithMap() {
        pauseTour(freezingCamera: false)
    }

    /// Stops any camera animation where the camera is now.
    func freezeCamera() {
        if let liveCamera {
            position = .camera(liveCamera)
        }
    }

    func openInMaps(_ project: Project) {
        guard let coordinate = coordinate(for: project) else { return }
        let mapItem: MKMapItem
        if #available(macOS 26.0, iOS 26.0, *) {
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            mapItem = MKMapItem(location: location, address: nil)
        } else {
            mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        mapItem.name = project.address
        mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    private func dropSelectionIfHidden() {
        if let project = selectedProject, !filter.matches(project, newIDs: newIDs) {
            selectedID = nil
        }
    }

    // MARK: - Debug launch options (set only by KBoxApp's debug hooks)

    /// - source: show this data set without saving the choice.
    /// - pretendNewCount: treat this many current listings as new, in memory only.
    /// - selectID: select this project once its data is in.
    public func applyDebugOptions(source: String?, pretendNewCount: Int?, selectID: String?) async {
        if let source = source.flatMap(DataSource.init) {
            switchSource(source, persist: false)
        }
        while case .loading = loadState { try? await Task.sleep(for: .milliseconds(100)) }
        if let count = pretendNewCount {
            persistsMemory = false
            let ids = ProjectOrdering.tour(projects, order: .buyableFirst).prefix(count).map(\.id)
            var entry = memory.sources[self.source] ?? ListingMemory.Entry()
            entry.unviewedIDs = Set(ids)
            memory.sources[self.source] = entry
        }
        if let selectID {
            select(selectID)
        }
    }

    /// Waits for the launch read of the SB9 cities, then describes it: per city, and each project found
    /// automatically (address and record numbers only).
    public func sb9Report() async -> String {
        while isRefreshingSB9 || sb9Statuses.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        var lines = sb9Statuses.map { "\($0.source.city): \($0.summary)" + ($0.error.map { " — \($0)" } ?? "") }
        if case .loaded(let dataset) = sb9State {
            let auto = dataset.projects.filter(\.autoDiscovered)
            let snapshotIDs = Set(sb9Snapshot?.projects.map(\.id) ?? [])
            let changed = dataset.projects.filter { project in
                guard snapshotIDs.contains(project.id),
                      let before = sb9Snapshot?.projects.first(where: { $0.id == project.id }) else { return false }
                return before.status != project.status || before.records != project.records
            }
            lines.append("projects: \(dataset.projects.count) (snapshot \(snapshotIDs.count), found \(auto.count), updated \(changed.count))")
            for project in changed {
                let before = sb9Snapshot?.projects.first { $0.id == project.id }
                lines.append("  updated \(project.id): \(before?.status.rawValue ?? "") → \(project.status.rawValue); records \(project.records.joined(separator: ", "))")
            }
            for project in auto {
                lines.append("  found \(project.city) | \(project.address) | \(project.status.rawValue) | \(project.type.rawValue) | \(project.records.joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Fetches aro.homes and writes the parsed listings (public listing fields only) as a snapshot file.
    public static func exportAroSnapshot(to url: URL) async throws -> Int {
        let snapshot = try await AroFetcher.fetchLive()
        try JSONFileStore(url: url).save(snapshot)
        return snapshot.homes.count
    }
}
