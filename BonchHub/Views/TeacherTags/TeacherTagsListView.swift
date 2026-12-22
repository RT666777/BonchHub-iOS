import SwiftUI

struct TeacherTagsListView: View {
    private var context: TeacherTagsContext

    init(teacherID: Int, teacherName: String) {
        context = TeacherTagsContext(teacherID: teacherID, teacherName: teacherName, lensSource: .selectable)
    }

    var body: some View {
        let entries = context.board?.listedEntries(in: context.lens) ?? []

        List {
            if context.showsKindPicker {
                Section {
                    TeacherTagKindPicker(selection: context.selectedKindBinding)
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
            }

            ForEach(TeacherTagCategory.allCases, id: \.self) { category in
                let categoryEntries = entries.filter { $0.tag.category == category }

                if !categoryEntries.isEmpty {
                    Section {
                        ForEach(categoryEntries) { entry in
                            row(entry)
                        }
                    } header: {
                        Label {
                            Text(category.title)
                        } icon: {
                            Image(systemName: category.systemImage)
                                .foregroundStyle(category.tint)
                        }
                    }
                }
            }

            Section {
            } footer: {
                Text("Если тег неверен или устарел, удерживайте его и выберите «Это не так». Голоса анонимны: никто не видит, кто какой тег отметил.")
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .navigationTitle("Как проходят пары")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    context.openPicker()
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Отметить теги")
            }
        }
        .teacherTagsPresentation(context)
    }

    @ViewBuilder
    private func row(_ entry: TeacherTagEntry) -> some View {
        if entry.tag.isPendingReview {
            HStack(spacing: 12) {
                Text(entry.tag.title)

                Spacer(minLength: 8)

                Text("На проверке")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.tag.title)
            .accessibilityValue(entry.accessibilityValue)
            .swipeActions {
                Button("Удалить", systemImage: "trash", role: .destructive) {
                    context.delete(entry)
                }
            }
        } else {
            Button {
                context.toggle(entry)
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.tag.title)
                            .foregroundStyle(entry.isDisagreedByMe ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))

                        if entry.disagreeCount > 0 {
                            Text(RussianPlural.counted(entry.disagreeCount, "человек против", "человека против", "человек против"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText(value: Double(entry.disagreeCount)))
                        }
                    }

                    Spacer(minLength: 8)

                    Text(entry.agreeCount, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(entry.agreeCount)))

                    voteMark(entry)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                TeacherTagVoteMenuItems(entry: entry, context: context)
            }
            .swipeActions(edge: .leading) {
                Button {
                    context.toggle(entry)
                } label: {
                    Label(entry.isVotedByMe ? "Снять" : "Согласен", systemImage: "hand.thumbsup")
                }
                .tint(.accentColor)
            }
            .swipeActions(edge: .trailing) {
                if entry.isReportable {
                    Button(role: .destructive) {
                        context.requestReport(entry)
                    } label: {
                        Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                    }
                }

                Button {
                    context.setVote(entry.isDisagreedByMe ? nil : .disagree, for: entry)
                } label: {
                    Label(entry.isDisagreedByMe ? "Снять" : "Не так", systemImage: "hand.thumbsdown")
                }
                .tint(.gray)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.tag.title)
            .accessibilityValue(entry.accessibilityValue)
            .accessibilityHint(entry.isVotedByMe ? "Снять отметку" : "Отметить, что согласны")
            .accessibilityAddTraits(entry.isVotedByMe ? [.isButton, .isSelected] : .isButton)
            .teacherTagAccessibilityActions(entry, context: context)
        }
    }

    private func voteMark(_ entry: TeacherTagEntry) -> some View {
        Image(systemName: entry.isDisagreedByMe ? "hand.thumbsdown.fill" : "checkmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(entry.isDisagreedByMe ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
            .frame(width: 22)
            .opacity(entry.myVote == nil ? 0 : 1)
            .contentTransition(.symbolEffect(.replace))
    }
}
