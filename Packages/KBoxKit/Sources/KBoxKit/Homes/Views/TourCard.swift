import SwiftUI

/// The project card and playback controls at the bottom of the map during a tour.
struct TourCard: View {
    let store: HomesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("巡览 \(store.tour.index + 1) / \(store.tour.stops.count)", systemImage: "airplane")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("顺序", selection: order) {
                    ForEach(TourOrder.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                Button {
                    store.stopTour()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("结束巡览")
                .accessibilityLabel("结束巡览")
            }

            if let project = store.tourProject {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(project.address)
                            .font(.title3.bold())
                        Text(City.displayName(project.city))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        StatusCapsule(status: project.status, title: store.name(for: project.status))
                        TypeLabel(type: project.type, title: store.name(for: project.type))
                        if let price = project.price {
                            Text(price.usdText)
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .foregroundStyle(project.status.textColor)
                        }
                    }
                    Text(project.firstSentence)
                        .font(.callout)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .id(project.id)
                .transition(.opacity)

                HStack(spacing: 14) {
                    Button { store.stepTour(by: -1) } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .help("上一个")
                    .accessibilityLabel("上一个")
                    Button { store.toggleTourPause() } label: {
                        Image(systemName: store.tour.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 20)
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .help(store.tour.isPaused ? "继续" : "暂停")
                    .accessibilityLabel(store.tour.isPaused ? "继续" : "暂停")
                    Button { store.stepTour(by: 1) } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .help("下一个")
                    .accessibilityLabel("下一个")
                    Spacer()
                    if let link = project.listingURL ?? project.redfin {
                        Link(destination: link) {
                            Label(project.listingURL != nil ? "在 Aro 官网打开" : "在 Redfin 打开", systemImage: "safari")
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(16)
        .frame(maxWidth: 560)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .padding(16)
        .animation(.easeInOut(duration: 0.25), value: store.tour.index)
    }

    private var order: Binding<TourOrder> {
        Binding(get: { store.tour.order }, set: { store.setTourOrder($0) })
    }
}
