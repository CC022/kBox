import SwiftUI

/// Status, type and city multi-selects; they apply to the list and the map.
struct HomeFilterView: View {
    @Bindable var store: HomesStore

    var body: some View {
        Form {
            Section {
                Toggle("只看能买的（在售 + 在建）", isOn: $store.filter.buyableOnly)
                if !store.newIDs.isEmpty {
                    Toggle("只看新增（\(store.newIDs.count)）", isOn: $store.filter.onlyNew)
                }
            }
            Section("状态") {
                ForEach(store.availableStatuses) { status in
                    Toggle(isOn: shown(!store.filter.hiddenStatuses.contains(status)) { store.filter.toggle(status) }) {
                        HStack(spacing: 6) {
                            Circle().fill(status.color).frame(width: 10, height: 10)
                            Text(store.name(for: status))
                            Spacer()
                            count(store.projects.filter { $0.status == status }.count)
                        }
                    }
                }
            }
            Section("类型") {
                ForEach(store.availableTypes) { type in
                    Toggle(isOn: shown(!store.filter.hiddenTypes.contains(type)) { store.filter.toggle(type) }) {
                        HStack(spacing: 6) {
                            Image(systemName: type.symbolName)
                                .frame(width: 18)
                                .foregroundStyle(.secondary)
                            Text(store.name(for: type))
                            Spacer()
                            count(store.projects.filter { $0.type == type }.count)
                        }
                    }
                }
            }
            Section("城市") {
                ForEach(store.allCities, id: \.self) { city in
                    Toggle(isOn: shown(!store.filter.hiddenCities.contains(city)) { store.filter.toggle(city: city) }) {
                        HStack {
                            Text(City.displayName(city))
                            Spacer()
                            count(store.projects.filter { $0.city == city }.count)
                        }
                    }
                }
            }
            Section {
                Button("全部显示") { store.filter.resetFilters() }
                    .disabled(!store.filter.hasActiveFilters)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 320, idealWidth: 340, minHeight: 520)
    }

    private func shown(_ isShown: Bool, toggle: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { isShown }, set: { _ in toggle() })
    }

    private func count(_ value: Int) -> some View {
        Text("\(value)")
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}
