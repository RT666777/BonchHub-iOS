import SwiftUI

struct ProfileViewHandlers: ViewModifier {
    @ObservedObject var viewModel: ProfileViewModel
    var scenePhase: ScenePhase
    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    viewModel.checkSystemNotificationPermissions()
                    revalidateSuggestions()
                }
            }
            .onAppear {
                viewModel.checkSystemNotificationPermissions()
                revalidateSuggestions()
            }
            .onChange(of: viewModel.isLoggedIn) { _, _ in
                revalidateSuggestions()
            }
            .onChange(of: viewModel.suggestionDraftKey) { _, _ in
                viewModel.isSuggestionSheetPresented = false
            }
            .sheet(isPresented: $viewModel.isUniversityLoginPresented) {
                UniversityLoginView(
                    isPresented: $viewModel.isUniversityLoginPresented,
                    viewModel: viewModel
                )
            }
            .sheet(isPresented: $viewModel.isSuggestionSheetPresented) {
                if let draftKey = viewModel.suggestionDraftKey {
                    SuggestionView(viewModel: viewModel, draftKey: draftKey)
                        .id(draftKey)
                }
            }
            .sheet(isPresented: $viewModel.isEditProfilePresented) {
                EditProfileView(viewModel: viewModel)
            }
            .alert("Уведомления выключены", isPresented: $viewModel.showSystemSettingsAlert) {
                Button("Настройки") { viewModel.openSystemSettings() }
                Button("Отмена", role: .cancel) { }
            } message: {
                Text("Разрешите уведомления в настройках iOS.")
            }
            .alert("Ошибка сессии", isPresented: $viewModel.showInvalidSessionAlert) {
                Button("Отмена", role: .cancel) { }
                Button("Перепривязать") { viewModel.prepareForRelink() }
                Button("Отвязать", role: .destructive) {
                    Task { await viewModel.unlinkUniversityAccount() }
                }
            } message: {
                Text("Сессия истекла. Автопосещение может не работать.")
            }
            .alert("Ошибка", isPresented: $viewModel.showLinkError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Сначала привяжите личный кабинет.")
            }
            .alert("Личный кабинет", isPresented: Binding(
                get: { viewModel.unlinkError != nil },
                set: { if !$0 { viewModel.unlinkError = nil } }
            )) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(viewModel.unlinkError ?? "")
            }
            .alert("Вы хотите отвязать аккаунт ЛК?", isPresented: $viewModel.showUniversityUnlinkConfirmation) {
                Button("Нет", role: .cancel) { }
                Button("Да", role: .destructive) {
                    Task { await viewModel.unlinkUniversityAccount() }
                }
            }
            .alert("Удаление аккаунта", isPresented: $viewModel.showDeleteConfirmation) {
                Button("Отмена", role: .cancel) { }
                Button("Удалить", role: .destructive) {
                    Task { await viewModel.deleteAccount() }
                }
            } message: {
                Text("Это действие необратимо. Все данные будут потеряны.")
            }
            .alert("Ошибка", isPresented: $viewModel.showDeleteErrorAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(viewModel.deleteError ?? "Неизвестная ошибка")
            }
            .alert("Действие завершено", isPresented: $viewModel.showManualAppleRevokeAlert) {
                Button("OK") { viewModel.logOut() }
            } message: {
                Text("Аккаунт удален. Отвяжите Apple ID вручную в настройках iOS.")
            }
    }

    private func revalidateSuggestions() {
        guard viewModel.isLoggedIn else { return }
        Task { await MySuggestionsStore.shared.revalidateIfNeeded() }
    }
}
