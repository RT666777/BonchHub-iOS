import SwiftUI

struct DatingFiltersSheet: View {
    @State private var store = DatingStore.shared
    @State private var filters = DatingStore.shared.filters
    @Environment(\.dismiss) private var dismiss

    private let courses = Array(1...6)

    var body: some View {
        NavigationStack {
            Form {
                if store.availableModes.count > 1 {
                    Section("Кого ищу") {
                        Picker("Режим", selection: $filters.mode) {
                            Label("Все", systemImage: "square.grid.2x2").tag(DatingMode?.none)
                            ForEach(store.availableModes) { mode in
                                Label(mode.title, systemImage: mode.systemImage).tag(Optional(mode))
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }

                Section("Возраст") {
                    Picker("От", selection: $filters.ageMin) {
                        ForEach(Array(DatingRules.ageRange.lowerBound...filters.ageMax), id: \.self) { age in
                            Text(DatingFormat.years(age)).tag(age)
                        }
                    }
                    Picker("До", selection: $filters.ageMax) {
                        ForEach(Array(filters.ageMin...DatingRules.ageRange.upperBound), id: \.self) { age in
                            Text(DatingFormat.years(age)).tag(age)
                        }
                    }
                }
                .pickerStyle(.menu)

                Section {
                    Toggle(isOn: $filters.verifiedOnly) {
                        Label {
                            Text("Только студенты СПбГУТ")
                        } icon: {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue)
                        }
                    }
                } footer: {
                    Text("Те, у кого в профиле привязан личный кабинет университета.")
                }

                Section {
                    DatingFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(courses, id: \.self) { course in
                            courseChip(course)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Курс")
                } footer: {
                    Text(filters.courses.isEmpty ? "Любой курс." : "Курс видно только у тех, кто открыл его в профиле.")
                }

                Section {
                    Button("Сбросить фильтры") {
                        withAnimation { filters = .default }
                    }
                    .disabled(filters.isDefault)
                }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    DatingCloseButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    DatingConfirmButton {
                        store.filters = filters
                        dismiss()
                    }
                    .disabled(filters == store.filters)
                }
            }
        }
        .presentationDetents([.large])
        .tint(.datingAccent)
        .sensoryFeedback(.selection, trigger: filters)
    }

    private func courseChip(_ course: Int) -> some View {
        let isOn = filters.courses.contains(course)
        return Button {
            if isOn { filters.courses.remove(course) } else { filters.courses.insert(course) }
        } label: {
            Text("\(course) курс")
                .font(.subheadline.weight(isOn ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background(isOn ? Color.datingAccent : Color(UIColor.tertiarySystemFill), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
