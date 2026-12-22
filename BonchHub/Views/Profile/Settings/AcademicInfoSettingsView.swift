import SwiftUI

struct AcademicInfoSettingsView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject private var store = AcademicInfoStore.shared

    var body: some View {
        Form {
            if !viewModel.isUniversityAccountLinked {
                notLinkedSection
            } else if let info = store.info {
                fieldsSection(info)
            } else if let loadError = store.loadError {
                failedSection(loadError)
            } else {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .winterListBackground()
        .navigationTitle("Учебные сведения")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.reload() }
        .task(id: viewModel.isUniversityAccountLinked) {
            guard viewModel.isUniversityAccountLinked else { return }
            await store.revalidateIfNeeded()
        }
    }

    private func fieldsSection(_ info: AcademicInfo) -> some View {
        Section {
            ForEach(AcademicField.allCases) { field in
                AcademicVisibilityRow(
                    field: field,
                    value: info.values[field],
                    isPending: info.syncedAt == nil,
                    isOn: Binding(
                        get: { store.info?.isVisible(field) ?? false },
                        set: { store.setVisible($0, for: field) }
                    )
                )
            }
        } header: {
            Text("Показывать в профиле")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Сведения приходят из личного кабинета СПбГУТ и обновляются сами — изменить их нельзя, только показать или скрыть. Включённые видят все, кто может открыть ваш профиль.")

                if let syncedAt = info.syncedAt {
                    Text("Обновлено \(syncedAt.formatted(.dateTime.day().month(.wide).hour().minute()))")
                }

                if let visibilityError = store.visibilityError {
                    Text(visibilityError)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var notLinkedSection: some View {
        Section {
            Button {
                viewModel.isUniversityLoginPresented = true
            } label: {
                TGRow(icon: "building.columns.fill", color: .blue, title: "Привязать личный кабинет")
            }
        } footer: {
            Text("Группа, курс и факультет берутся из личного кабинета СПбГУТ — поэтому им можно доверять. Привяжите кабинет, чтобы показать их в профиле.")
        }
    }

    private func failedSection(_ message: String) -> some View {
        Section {
            Button("Повторить") {
                Task { await store.reload() }
            }
        } footer: {
            Text(message)
        }
    }
}

private struct AcademicVisibilityRow: View {
    let field: AcademicField
    let value: String?
    let isPending: Bool
    @Binding var isOn: Bool

    private var missingText: String {
        isPending ? "Загружается из личного кабинета…" : "Нет в личном кабинете"
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                TGIconBox(icon: field.systemImage, color: field.tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(field.title)
                        .foregroundStyle(.primary)

                    if let value {
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(missingText)
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .disabled(value == nil)
        .accessibilityHint(value.map { "\($0). \(AcademicInfoCopy.source)" } ?? missingText)
    }
}

struct AcademicInfoPrivacyRow: View {
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject private var store = AcademicInfoStore.shared

    var body: some View {
        ProfileNavigationRow(destination: .academicInfo) {
            HStack(spacing: 12) {
                TGIconBox(icon: "person.text.rectangle.fill", color: .indigo)
                Text("Учебные сведения")
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                ViewThatFits(in: .horizontal) {
                    Text(summary)
                    Text(compactSummary)
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .task {
            guard viewModel.isUniversityAccountLinked else { return }
            await store.revalidateIfNeeded()
        }
    }

    private var compactSummary: String {
        guard viewModel.isUniversityAccountLinked, let info = store.info else { return summary }
        let shown = info.publicEntries.count
        guard shown > 0, shown < AcademicField.allCases.count else { return summary }
        return "\(shown) из \(AcademicField.allCases.count)"
    }

    private var summary: String {
        guard viewModel.isUniversityAccountLinked else { return "Нет кабинета" }
        guard let info = store.info else { return "" }
        let shown = info.publicEntries.map(\.field)
        switch shown.count {
        case 0: return "Скрыты"
        case AcademicField.allCases.count: return "Все"
        default:
            return shown.enumerated()
                .map { $0.offset == 0 ? $0.element.title : $0.element.title.lowercased() }
                .joined(separator: ", ")
        }
    }
}
