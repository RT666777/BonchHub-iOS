import SwiftUI
import UIKit

struct AcademicInfoRow: View {
    let entry: AcademicEntry

    var body: some View {
        ProfileInfoRow(title: entry.field.title) {
            Text(entry.value)
                .font(ProfileInfoMetrics.valueFont)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(AcademicInfoCopy.source)
    }
}

enum AcademicInfoCopy {
    static let source = "Подтверждено личным кабинетом СПбГУТ"
}

extension View {
    func academicInfoContextMenu<Actions: View>(
        _ entry: AcademicEntry,
        toast: Binding<ToastMessage?>,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) -> some View {
        let actions = actions()
        return contextMenu {
            Section(AcademicInfoCopy.source) {
                Button {
                    UIPasteboard.general.string = entry.value
                    HapticManager.shared.notification(.success)
                    toast.wrappedValue = ToastMessage(entry.field.copiedMessage)
                } label: {
                    Label("Скопировать", systemImage: "doc.on.doc")
                }

                actions
            }
        }
    }
}

private extension AcademicField {
    var copiedMessage: String {
        switch self {
        case .group: return "Группа скопирована"
        case .course: return "Курс скопирован"
        case .faculty: return "Факультет скопирован"
        }
    }
}

extension AcademicField {
    var systemImage: String {
        switch self {
        case .group: return "person.3.fill"
        case .course: return "graduationcap.fill"
        case .faculty: return "building.columns.fill"
        }
    }

    var tint: Color {
        switch self {
        case .group: return .blue
        case .course: return .indigo
        case .faculty: return .teal
        }
    }
}
