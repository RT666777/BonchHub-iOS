import SwiftUI
import UIKit

struct OwnProfileInfoSection: View {
    @ObservedObject var viewModel: ProfileViewModel
    @Binding var toast: ToastMessage?

    @ObservedObject private var academicStore = AcademicInfoStore.shared
    @Environment(\.openProfileDestination) private var openDestination

    private var academicEntries: [AcademicEntry] {
        guard viewModel.isUniversityAccountLinked else { return [] }
        return academicStore.info?.publicEntries ?? []
    }

    private var description: String? {
        let text = viewModel.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var body: some View {
        Section {
            if let username = viewModel.username {
                UsernameInfoRow(
                    username: username,
                    displayName: viewModel.formattedName,
                    avatarURL: viewModel.avatarUrl,
                    onCopied: { toast = $0 },
                    onEdit: editUsername
                )
                .profileInfoRowInsets()
            } else {
                UsernamePlaceholderRow(action: editUsername)
                    .profileInfoRowInsets()
            }

            if let description {
                ProfileInfoRow(title: "О себе") {
                    MentionText(text: description)
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .profileInfoRowInsets()
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = description
                        HapticManager.shared.notification(.success)
                        toast = ToastMessage("Текст скопирован")
                    } label: {
                        Label("Скопировать", systemImage: "doc.on.doc")
                    }

                    Button {
                        viewModel.isEditProfilePresented = true
                    } label: {
                        Label("Изменить", systemImage: "pencil")
                    }
                }
            }

            ForEach(academicEntries) { entry in
                AcademicInfoRow(entry: entry)
                    .profileInfoRowInsets()
                    .academicInfoContextMenu(entry, toast: $toast) {
                        Button {
                            openDestination(.academicInfo)
                        } label: {
                            Label("Настроить показ", systemImage: "eye")
                        }
                    }
            }
        }
        .task {
            guard viewModel.isUniversityAccountLinked else { return }
            await academicStore.revalidateIfNeeded()
        }
    }

    private func editUsername() {
        openDestination(.username)
    }
}

private struct UsernamePlaceholderRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProfileInfoRow(title: "Имя пользователя") {
                    Text("Выбрать имя")
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(Color.accentColor)
                }

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, ProfileInfoMetrics.sideInset)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(ProfileInfoRowButtonStyle())
        .accessibilityLabel("Имя пользователя не выбрано")
        .accessibilityHint("Выбрать имя, по которому вас смогут найти")
    }
}
