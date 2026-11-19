import SwiftUI

/// Status capsule in the same colour as the pins.
struct StatusCapsule: View {
    let status: Status
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.textColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(status.color.opacity(0.18), in: Capsule())
            .overlay(Capsule().strokeBorder(status.color.opacity(0.55), lineWidth: 1))
            .fixedSize()
    }
}

struct TypeLabel: View {
    let type: ProjectType
    let title: String

    var body: some View {
        Label(title, systemImage: type.symbolName)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

/// Marks a project read from a city's permit system rather than curated by hand. Quiet, unlike NEW.
struct AutoDiscoveredBadge: View {
    private static let tint = Color.adaptive(light: 0x4A6A8A, dark: 0x9DB7D2)

    var body: some View {
        Label("自动发现", systemImage: "antenna.radiowaves.left.and.right")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Self.tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Self.tint.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(Self.tint.opacity(0.35), lineWidth: 0.5))
            .fixedSize()
            .help("从市政府许可系统自动读到的项目，没有手动整理的说明")
    }
}

/// The `caution` field, impossible to miss.
struct CautionBox: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(CautionStyle.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text("注意")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CautionStyle.tint)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(CautionStyle.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(CautionStyle.border, lineWidth: 1))
    }
}

struct CityHeader: View {
    let city: String
    let count: Int

    var body: some View {
        HStack {
            Text(City.displayName(city))
            Spacer()
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// Round pin: colour is the status, icon is the type.
struct PinGlyph: View {
    let status: Status
    let type: ProjectType
    var size: CGFloat = 28

    var body: some View {
        Circle()
            .fill(status.color)
            .overlay {
                Image(systemName: type.symbolName)
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(status.glyphColor)
            }
            .frame(width: size, height: size)
    }
}

struct ProjectPin: View {
    static let size: CGFloat = 28
    static let selectedScale: CGFloat = 1.45

    let project: Project
    let statusName: String
    let isSelected: Bool
    let isNew: Bool
    let showsLabel: Bool

    var body: some View {
        PinGlyph(status: project.status, type: project.type, size: Self.size)
            .overlay {
                Circle().strokeBorder(.white, lineWidth: isSelected ? 3 : 1.5)
            }
            .scaleEffect(isSelected ? Self.selectedScale : 1)
            .shadow(color: .black.opacity(isSelected ? 0.45 : 0.3), radius: isSelected ? 6 : 2, y: isSelected ? 3 : 1)
            .background {
                if isNew {
                    NewListingHalo(diameter: Self.size * (isSelected ? Self.selectedScale : 1) + 10)
                }
            }
            .overlay(alignment: .top) {
                if isNew {
                    NewBadge(compact: true)
                        .offset(y: -(Self.size * (isSelected ? Self.selectedScale : 1) / 2 + 4))
                }
            }
            // The label sits in an overlay so it never changes the pin's size: the anchor stays its centre.
            .overlay(alignment: .leading) {
                if showsLabel {
                    label.offset(x: labelOffset)
                }
            }
            .animation(.spring(duration: 0.3), value: isSelected)
            .animation(.easeInOut(duration: 0.2), value: showsLabel)
            .accessibilityElement()
            .accessibilityLabel("\(project.address)，\(statusName)\(isNew ? "，新房源" : "")")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var label: some View {
        Text(project.address)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(project.status.color.opacity(0.6), lineWidth: 1))
            .fixedSize()
            .transition(.opacity)
    }

    private var labelOffset: CGFloat {
        let visibleRadius = Self.size * (isSelected ? Self.selectedScale : 1) / 2
        return Self.size / 2 + visibleRadius + (isNew ? 9 : 4)
    }
}
