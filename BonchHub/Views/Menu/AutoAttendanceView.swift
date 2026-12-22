import SwiftUI

struct AutoAttendanceView: View {
    @ObservedObject var viewModel: ProfileViewModel
    
    var body: some View {
        Form {
            Section {
                TGToggleRow(
                    icon: "checkmark.circle.badge.questionmark.fill",
                    color: .green,
                    title: "Отмечать на занятиях",
                    isOn: Binding(
                        get: { viewModel.isAutoAttendanceOn },
                        set: { viewModel.handleAutoAttendanceToggle($0) }
                    )
                )
            } footer: {
                Text("Автоматически отмечать присутствие на занятиях, когда они начинаются.")
            }
            
            if viewModel.isAutoAttendanceOn && !viewModel.availableSubjects.isEmpty {
                Section(header: Text("Выбранные предметы"), footer: Text("Оставьте все невыбранными для автоматической отметки на всех занятиях. Удерживайте предмет, чтобы выбрать конкретный тип занятия.")) {
                    Button(action: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            viewModel.toggleAllAutomarkSubjects()
                        }
                    }) {
                        Text(viewModel.areAllAutomarkSubjectsSelected ? "Снять выбор со всех" : "Выбрать все")
                            .foregroundColor(.blue)
                    }
                    
                    ForEach(viewModel.availableSubjects, id: \.self) { subject in
                        Button(action: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                viewModel.toggleAutomarkSubject(subject)
                            }
                        }) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(subject)
                                        .foregroundColor(.primary)
                                    let summary = viewModel.automarkSelectionSummary(for: subject) ?? ""
                                    Text(summary)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .opacity(summary.isEmpty ? 0 : 1)
                                        .frame(height: summary.isEmpty ? 0 : nil)
                                        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: summary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Spacer()
                                if viewModel.isAutomarkSubjectSelected(subject) {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.blue)
                                        .transition(.scale(scale: 0.75).combined(with: .opacity))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    viewModel.toggleAutomarkSubject(subject)
                                }
                            } label: {
                                Label(
                                    "Все типы",
                                    systemImage: viewModel.selectedSubjects.contains(subject) ? "checkmark.circle.fill" : "circle"
                                )
                            }
                            
                            ForEach(viewModel.availableSubjectTypes[subject] ?? [], id: \.self) { type in
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                        viewModel.toggleAutomarkSubjectType(subject: subject, type: type)
                                    }
                                } label: {
                                    Label(
                                        type,
                                        systemImage: viewModel.isAutomarkSubjectTypeSelected(subject: subject, type: type) ? "checkmark.circle.fill" : "circle"
                                    )
                                }
                            }
                        }
                        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: viewModel.isAutomarkSubjectSelected(subject))
                        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: viewModel.automarkSelectionSummary(for: subject))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .winterListBackground()
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: viewModel.isAutoAttendanceOn)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: viewModel.availableSubjects)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: viewModel.selectedSubjects)
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: viewModel.selectedSubjectTypes)
        .navigationTitle("Автопосещение")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.syncAutomarkStatus(uid: viewModel.lastUserId) }
    }
}
