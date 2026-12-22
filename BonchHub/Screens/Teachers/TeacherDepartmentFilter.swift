import SwiftUI

struct TeacherDepartmentChip: View {
    let selection: TeacherDepartment?
    let onChoose: () -> Void
    let onClear: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 34

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChoose) {
                HStack(spacing: 5) {
                    Text(selection?.shortTitle ?? "Кафедра")
                        .lineLimit(1)
                    if selection == nil {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, selection == nil ? 12 : 6)
                .frame(minHeight: height)
                .contentShape(Capsule())
            }
            .accessibilityLabel("Кафедра")
            .accessibilityValue(selection?.title ?? "Все кафедры")
            .accessibilityHint("Выбрать кафедру")

            if selection != nil {
                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .padding(.leading, 2)
                        .padding(.trailing, 12)
                        .frame(minHeight: height)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Показать все кафедры")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(selection == nil ? Color.primary : Color.white)
        .background {
            Capsule()
                .fill(selection == nil
                      ? Color(UIColor.secondarySystemGroupedBackground)
                      : Color.accentColor)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct TeacherDepartmentPicker: View {
    let catalog: TeacherDepartmentCatalog
    let selection: TeacherDepartment.ID?
    let onSelect: (TeacherDepartment.ID?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var sections: [TeacherDepartmentCatalog.Section] {
        catalog.sections(matching: trimmedQuery)
    }

    var body: some View {
        NavigationStack {
            List {
                if trimmedQuery.isEmpty {
                    Section {
                        row(title: "Все кафедры", subtitle: nil, count: nil, isSelected: selection == nil) {
                            choose(nil)
                        }
                    }
                }

                ForEach(sections) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            row(
                                title: entry.department.title,
                                subtitle: entry.department.abbreviation,
                                count: entry.teacherCount,
                                isSelected: entry.id == selection
                            ) {
                                choose(entry.id)
                            }
                        }
                    } header: {
                        if let title = Self.title(for: section.kind) {
                            Text(title)
                        }
                    } footer: {
                        if section.id == sections.last?.id,
                           trimmedQuery.isEmpty,
                           catalog.knownCount < catalog.totalCount {
                            Text("Кафедра известна у \(catalog.knownCount) из \(catalog.totalCount) преподавателей: у остальных её не указывает сайт вуза.")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if sections.isEmpty, !trimmedQuery.isEmpty {
                    ContentUnavailableView.search(text: trimmedQuery)
                }
            }
            .navigationTitle("Кафедра")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Название или сокращение"
            )
            .toolbar {
                DismissToolbarItem(.close) {
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private static func title(for kind: TeacherDepartment.Kind) -> String? {
        switch kind {
        case .department: nil
        case .baseDepartment: "Базовые кафедры"
        case .other: "Другие подразделения"
        }
    }

    private func row(
        title: String,
        subtitle: String?,
        count: Int?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(Color(UIColor.label))
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(Color(UIColor.secondaryLabel))
                    }
                }

                Spacer(minLength: 8)

                if let count {
                    Text(count, format: .number)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Color(UIColor.secondaryLabel))
                }

                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ id: TeacherDepartment.ID?) {
        onSelect(id)
        dismiss()
    }
}
