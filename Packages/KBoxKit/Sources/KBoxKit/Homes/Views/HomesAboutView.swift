import SwiftUI

/// Where the data comes from, how fresh it is, what was redacted, and the legend.
struct HomesAboutView: View {
    let store: HomesStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch store.source {
                    case .sb9: sb9Info
                    case .aro: aroInfo
                    }
                    newListingsInfo
                    legend
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("关于数据 · \(store.source.title)")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 460, idealWidth: 520, minHeight: 560, idealHeight: 660)
    }

    private var sb9Info: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("数据截至 \(store.dataset?.asOf ?? "未知")")
                    .font(.title3.bold())
                Text("共 \(store.projects.count) 个项目（其中 \(store.projects.filter(\.autoDiscovered).count) 个自动发现），分布在 \(store.allCities.count) 个城市。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("数据来源").font(.headline)
                Text("基础是一份手动整理的快照（\(store.dataset?.asOf ?? "")）：中文概况、Redfin 链接、在售价格和注意事项都来自它。每次启动（或 ⌘R）再读取各市公开的许可系统，已知项目只更新状态和许可编号（状态只往前走），新出现的项目标为「自动发现」。")
                    .fixedSize(horizontal: false, vertical: true)
                SB9SourcesDetail(statuses: store.sb9Statuses)
                    .padding(-16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("只读取许可的编号、类型、状态、地址和日期。业主、申请人、承包商和职员的姓名都不读取；许可的文字描述只用来判断是不是 SB9 项目，不保存。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            CautionBox(text: "项目状态可能已经变化，许可也可能被修改或撤销。买房前请自己到各市政府网站核实许可状态，并以官方记录和房源最新信息为准。")
        }
    }

    private var aroInfo: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.aroOrigin?.description ?? "正在读取…")
                    .font(.title3.bold())
                Text("共 \(store.projects.count) 栋 Aro Homes 房源，分布在 \(store.allCities.count) 个城市。")
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("数据来源").font(.headline)
                Text("每次启动（或点刷新）时实时读取 aro.homes 官网的 Buy an Aro 和 Our Homes 两个页面，只取房源本身的公开信息：地址、价格、面积、开放日、坐标、状态和照片链接。读不到时依次改用上次读到的结果和 app 里打包的快照。网页本身不会保存。")
                    .fixedSize(horizontal: false, vertical: true)
                Text("官网上有几栋房子的坐标明显不对（和别的房子重复，或者落在别的城市），这些会按地址重新查坐标。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            CautionBox(text: "价格和状态以 Aro 官网和 MLS 的最新信息为准。官网改版可能导致读取失败，这时会退回到上次的结果或快照，并在列表顶部提示。")
        }
    }

    private var newListingsInfo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("新房源").font(.headline)
            } icon: {
                Image(systemName: "sparkles").foregroundStyle(NewListing.gradient)
            }
            Text("每次读到数据都会记下当时有哪些房源。之后出现的新房源会一直高亮，直到你点开它，或者点横幅上的「全部标为已看」。第一次使用时只记录，不高亮。这些记录只存在这台设备上。")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("图例").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(store.availableStatuses) { status in
                    GridRow {
                        Circle().fill(status.color).frame(width: 14, height: 14)
                        StatusCapsule(status: status, title: store.name(for: status))
                        Text("\(store.projects.filter { $0.status == status }.count) 个")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(store.availableTypes) { type in
                    GridRow {
                        PinGlyph(status: .completed, type: type, size: 22)
                        Text(store.name(for: type))
                        Text("\(store.projects.filter { $0.type == type }.count) 个")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text("地图上每个项目周围的半透明圆圈表示大致的地块位置（半径约 25 米），不是精确的地界。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
