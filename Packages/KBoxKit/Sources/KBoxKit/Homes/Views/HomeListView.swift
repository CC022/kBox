import SwiftUI

/// Projects grouped by city, with the data switch and filters on top.
struct HomeListView: View {
    @Bindable var store: HomesStore
    @State private var showingFilters = false

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: selection) {
                ForEach(store.cityGroups) { group in
                    Section {
                        ForEach(group.projects) { project in
                            ProjectRow(store: store, project: project)
                                .tag(project.id)
                        }
                    } header: {
                        CityHeader(city: group.city, count: group.projects.count)
                    }
                }
            }
            .onChange(of: store.selectedID) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .overlay { stateOverlay }
        .safeAreaInset(edge: .top, spacing: 0) {
            HomesListHeader(store: store, showingFilters: $showingFilters)
        }
        #if os(iOS)
        .searchable(text: $store.filter.searchText, prompt: store.source.searchPrompt)
        .navigationTitle(store.source.listTitle)
        #endif
    }

    @ViewBuilder
    private var stateOverlay: some View {
        switch store.loadState {
        case .loading:
            ProgressView(store.source == .aro ? "正在读取 Aro 官网…" : "正在读取数据…")
        case .failed(let message):
            ContentUnavailableView {
                Label("数据读取失败", systemImage: "exclamationmark.triangle.fill")
            } description: {
                Text(message).textSelection(.enabled)
            } actions: {
                Button("重新读取") { store.reloadCurrentSource() }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded where store.filteredProjects.isEmpty:
            ContentUnavailableView {
                Label("没有符合条件的项目", systemImage: "magnifyingglass")
            } description: {
                Text("换个关键词，或者放宽筛选条件。")
            } actions: {
                Button("清除搜索和筛选") {
                    store.filter.searchText = ""
                    store.filter.resetFilters()
                }
            }
        case .loaded:
            EmptyView()
        }
    }

    private var selection: Binding<String?> {
        Binding(get: { store.selectedID }, set: { store.select($0) })
    }
}

/// Data switch, where Aro data came from, counts, 只看能买的, the new-listings chip and the filter popover.
struct HomesListHeader: View {
    @Bindable var store: HomesStore
    @Binding var showingFilters: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("数据", selection: sourceBinding) {
                ForEach(DataSource.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("切换 SB9 分地项目和 Aro Homes 房源（⌘1 / ⌘2）")

            switch store.source {
            case .aro: AroOriginRow(store: store)
            case .sb9: SB9SourcesRow(store: store)
            }

            HStack {
                Toggle("只看能买的", isOn: $store.filter.buyableOnly)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help("只显示在售和施工中（在建）的")
                Spacer()
                if !store.newIDs.isEmpty {
                    NewListingsChip(store: store)
                        .transition(.scale.combined(with: .opacity))
                }
                Button {
                    showingFilters.toggle()
                } label: {
                    Label("筛选", systemImage: store.filter.hasActiveFilters
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
                .buttonStyle(.borderless)
                .popover(isPresented: $showingFilters, arrowEdge: .bottom) {
                    HomeFilterView(store: store)
                }
            }
            HStack(spacing: 6) {
                Text("显示 \(store.filteredProjects.count) / \(store.projects.count) 个")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if store.filter.hasActiveFilters {
                    Button("重置") { store.filter.resetFilters() }
                        .font(.caption)
                        .linkButtonStyle()
                }
            }
        }
        .animation(.snappy, value: store.newIDs.isEmpty)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var sourceBinding: Binding<DataSource> {
        Binding(get: { store.source }, set: { store.switchSource($0) })
    }
}

/// One mark per city: read live, from the last read, or snapshot only. Click for the details.
struct SB9SourcesRow: View {
    let store: HomesStore
    @State private var showingDetails = false

    var body: some View {
        Button {
            showingDetails.toggle()
        } label: {
            HStack(spacing: 8) {
                if store.sb9Statuses.isEmpty {
                    Text(store.isRefreshingSB9 ? "正在读取各市许可系统…" : "各市许可系统")
                } else {
                    ForEach(store.sb9Statuses, id: \.source) { status in
                        HStack(spacing: 2) {
                            Image(systemName: status.symbol)
                                .foregroundStyle(color(for: status))
                            Text(status.source.shortName)
                        }
                    }
                }
                Spacer(minLength: 0)
                if store.isRefreshingSB9 {
                    ProgressView().controlSize(.small)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("各市数据的来源和更新时间")
        .popover(isPresented: $showingDetails, arrowEdge: .bottom) {
            SB9SourcesDetail(statuses: store.sb9Statuses)
        }
    }

    private func color(for status: CitySourceStatus) -> Color {
        switch status.state {
        case .live: status.error == nil ? .green : CautionStyle.tint
        case .cached: CautionStyle.tint
        case .snapshot: status.isManual ? .secondary : CautionStyle.tint
        }
    }
}

/// Per city: system, freshness, record count, and why a read failed.
struct SB9SourcesDetail: View {
    let statuses: [CitySourceStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SB9 数据来源").font(.headline)
            ForEach(statuses, id: \.source) { status in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(City.displayName(status.source.city)).font(.callout.weight(.semibold))
                        Spacer()
                        Text(status.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(status.source.systemName).font(.caption).foregroundStyle(.secondary)
                    if let error = status.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(CautionStyle.tint)
                    }
                }
            }
            Text("自动读取的记录会合并进手动整理的快照：已知项目只更新状态和许可编号，新出现的项目标为「自动发现」。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 380)
    }
}

/// Whether the Aro listings are live, cached or the bundled snapshot, plus a refresh button.
struct AroOriginRow: View {
    let store: HomesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let origin = store.aroOrigin {
                    Image(systemName: origin.isLive ? "dot.radiowaves.left.and.right" : "wifi.slash")
                        .foregroundStyle(origin.isLive ? Color.green : CautionStyle.tint)
                    Text(origin.description)
                } else {
                    Text("正在连接 aro.homes…")
                }
                Spacer()
                if store.isRefreshingAro {
                    ProgressView().controlSize(.small)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let error = store.aroLiveError {
                Label("实时抓取失败：\(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(CautionStyle.tint)
                    .lineLimit(2)
            }
        }
    }
}

struct ProjectRow: View {
    let store: HomesStore
    let project: Project

    var body: some View {
        let isNew = store.isNew(project.id)
        HStack(alignment: .top, spacing: 10) {
            PinGlyph(status: project.status, type: project.type, size: 24)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(project.address)
                        .font(.headline)
                        .lineLimit(1)
                    if isNew {
                        NewBadge()
                    }
                    if project.autoDiscovered {
                        AutoDiscoveredBadge()
                    }
                }
                HStack(spacing: 6) {
                    StatusCapsule(status: project.status, title: store.name(for: project.status))
                    TypeLabel(type: project.type, title: store.name(for: project.type))
                }
                if let price = project.price {
                    HStack(spacing: 6) {
                        Text(price.usdText)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(project.status.textColor)
                        if project.status != .onMarket {
                            Text(project.priceTitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if store.coordinate(for: project) == nil {
                    Label("正在查找位置…", systemImage: "location.slash")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
        .overlay(alignment: .leading) {
            if isNew {
                Capsule()
                    .fill(NewListing.gradient)
                    .frame(width: 3)
                    .padding(.vertical, 2)
                    .offset(x: -8)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: isNew)
    }
}
