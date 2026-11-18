import SwiftUI

/// The look of listings that are new since an earlier launch: an orange-to-pink gradient
/// used for the NEW tag, the halo around pins, the bar in the list and the banner over the map.
enum NewListing {
    static let start = Color(red: 1.0, green: 0.48, blue: 0.27)  // #FF7A45
    static let end = Color(red: 1.0, green: 0.24, blue: 0.50)    // #FF3D7F
    static let gradient = LinearGradient(colors: [start, end], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let angular = AngularGradient(colors: [start, end, start], center: .center)
}

/// "NEW" (or another short word) on the gradient.
struct NewBadge: View {
    var text = "NEW"
    var compact = false

    var body: some View {
        Text(text)
            .font(.system(size: compact ? 9 : 10.5, weight: .heavy, design: .rounded))
            .tracking(compact ? 0.4 : 0.6)
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 5 : 7)
            .padding(.vertical, compact ? 1.5 : 2.5)
            .background(NewListing.gradient, in: Capsule())
            .shadow(color: NewListing.end.opacity(0.35), radius: 3, y: 1)
            .fixedSize()
            .accessibilityLabel("新房源")
    }
}

/// A gradient ring around a pin that keeps sending out a soft pulse; a still ring with Reduce Motion.
struct NewListingHalo: View {
    let diameter: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .stroke(NewListing.gradient, lineWidth: 2)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(pulsing ? 1.7 : 1)
                    .opacity(pulsing ? 0 : 0.85)
            }
            Circle()
                .stroke(NewListing.angular, lineWidth: 3)
                .frame(width: diameter, height: diameter)
                .shadow(color: NewListing.end.opacity(0.5), radius: 4)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

/// Floating banner over the map: how many listings are new, and ways to look at them.
struct NewListingsBanner: View {
    @Bindable var store: HomesStore

    var body: some View {
        let count = store.newIDs.count
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NewListing.gradient)
                .symbolEffect(.pulse, options: .repeat(2))
            VStack(alignment: .leading, spacing: 1) {
                Text("新上 \(count) \(store.source == .aro ? "栋房源" : "个项目")")
                    .font(.headline)
                Text("上次之后新加入，点开看过就不再高亮")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
            Divider().frame(height: 26)
            Button {
                store.startTour(onlyNew: true)
            } label: {
                Label("逐个看看", systemImage: "play.fill")
            }
            .buttonStyle(GradientButtonStyle())
            Toggle(isOn: $store.filter.onlyNew) {
                Label("只看新增", systemImage: "line.3.horizontal.decrease")
            }
            .toggleStyle(.button)
            Button {
                withAnimation(.snappy) { store.markAllNewViewed() }
            } label: {
                Image(systemName: "checkmark.circle")
            }
            .buttonStyle(.borderless)
            .help("全部标为已看")
            .accessibilityLabel("全部标为已看")
        }
        .controlSize(.regular)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .floatingGlass()
        .overlay(Capsule().strokeBorder(NewListing.gradient.opacity(0.55), lineWidth: 1))
    }
}

/// White label on the gradient, slightly dimmed while pressed.
struct GradientButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(NewListing.gradient, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// Filter chip in the list header: ✨ 新增 3, highlighted while it filters.
struct NewListingsChip: View {
    @Bindable var store: HomesStore

    var body: some View {
        let isOn = store.filter.onlyNew
        Button {
            store.filter.onlyNew.toggle()
        } label: {
            Label("新增 \(store.newIDs.count)", systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(NewListing.gradient))
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background {
                    if isOn {
                        Capsule().fill(NewListing.gradient)
                    } else {
                        Capsule().strokeBorder(NewListing.gradient, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(isOn ? "显示全部" : "只看新加入的")
    }
}

extension View {
    /// Liquid Glass where available (macOS / iPadOS 26), a material capsule before that.
    @ViewBuilder
    func floatingGlass() -> some View {
        if #available(macOS 26.0, iOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
        }
    }
}
