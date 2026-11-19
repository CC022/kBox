import MapKit
import SwiftUI

/// Everything about one project. Opening it also marks a new listing as seen.
struct HomeDetailView: View {
    let store: HomesStore
    let project: Project
    /// Whether it was new when it was opened; it stops being new right away, but the tag stays while it is open.
    @State private var wasNew = false
    @State private var lookAroundScene: MKLookAroundScene?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let photo = project.photo {
                    photoView(photo)
                }
                header
                facts
                if let caution = project.caution {
                    CautionBox(text: caution)
                }
                section("概况") {
                    Text(project.summary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if !project.records.isEmpty {
                    records
                }
                actions
                if let lookAroundScene {
                    section("街景 Look Around") {
                        LookAroundPreview(initialScene: lookAroundScene)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.canvasBackground)
        .task(id: project.id) {
            lookAroundScene = nil
            lookAroundScene = await fetchLookAroundScene()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(project.address)
                    .font(.title2.bold())
                    .textSelection(.enabled)
                Text(City.displayName(project.city) + ", CA")
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    StatusCapsule(status: project.status, title: store.name(for: project.status))
                    TypeLabel(type: project.type, title: store.name(for: project.type))
                    if wasNew {
                        NewBadge(text: "新上线")
                    }
                    if project.autoDiscovered {
                        AutoDiscoveredBadge()
                    }
                }
            }
            Spacer()
            Button {
                store.select(nil)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("关闭详情")
            .accessibilityLabel("关闭详情")
        }
        .onChange(of: project.id, initial: true) {
            // The store marks it seen when it is selected, so ask the memory of this open, not the store.
            wasNew = store.openedNewIDs.contains(project.id)
        }
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            factRow("城市", City.displayName(project.city))
            factRow("状态", store.name(for: project.status))
            factRow("类型", store.name(for: project.type))
            factRow("开发商", project.developer ?? "未公开")
            if let sqft = project.sqft {
                factRow("面积", "\(sqft.groupedText) 尺")
            }
            if let openHouse = project.openHouse {
                factRow("开放日", openHouse)
            }
            if let price = project.price {
                GridRow {
                    Text(project.priceTitle).foregroundStyle(.secondary)
                    Text(price.usdText)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(project.status.textColor)
                }
            }
        }
        .font(.callout)
    }

    private func factRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }

    private var records: some View {
        section("许可编号") {
            VStack(alignment: .leading, spacing: 6) {
                if let source = PermitSource(rawValue: project.city), PermitSource.automatic.contains(source) {
                    Text("来自 \(source.systemName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(project.records, id: \.self) { record in
                    HStack {
                        Text(record)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            Clipboard.copy(record)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .help("复制 \(record)")
                        .accessibilityLabel("复制 \(record)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                }
                if project.records.count > 1 {
                    Button("全部复制") {
                        Clipboard.copy(project.records.joined(separator: "\n"))
                    }
                    .linkButtonStyle()
                    .font(.caption)
                }
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                store.pushInSelected()
            } label: {
                Label("3D 推近", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.coordinate(for: project) == nil)

            Button {
                store.openInMaps(project)
            } label: {
                Label("在地图 app 中导航", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(store.coordinate(for: project) == nil)

            if let listing = project.listingURL {
                Link(destination: listing) {
                    Label("在 Aro 官网打开", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            if let redfin = project.redfin {
                Link(destination: redfin) {
                    Label("在 Redfin 打开", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            ForEach(project.extraLinks, id: \.url) { link in
                Link(destination: link.url) {
                    Label(link.label, systemImage: "link")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }

    /// Loaded only when the detail opens.
    private func photoView(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                Color.clear
            default:
                Rectangle().fill(.quaternary).overlay(ProgressView())
            }
        }
        .frame(height: 190)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    /// A scene when Apple has Look Around imagery here; nil hides the section.
    private func fetchLookAroundScene() async -> MKLookAroundScene? {
        guard let coordinate = store.coordinate(for: project) else { return nil }
        return try? await MKLookAroundSceneRequest(coordinate: coordinate).scene
    }
}
