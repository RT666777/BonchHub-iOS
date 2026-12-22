import SwiftUI

struct UniversityLoginView: View {
    @Binding var isPresented: Bool
    @ObservedObject var viewModel: ProfileViewModel
    
    @State private var login = ""
    @State private var password = ""
    @FocusState private var focusedField: Field?
    
    enum Field {
        case login, password
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text("Данные от личного кабинета")
                ) {
                    TextField("Email (как логин)", text: $login)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .login)
                    
                    SecureField("Пароль", text: $password)
                        .textContentType(.password)
                        .focused($focusedField, equals: .password)
                }
                
                Section {
                    Button {
                        Task {
                            await viewModel.linkUniversityAccount(login: login, pass: password)
                        }
                    } label: {
                        HStack {
                            if viewModel.isLinkingLoading {
                                ProgressView()
                                    .tint(.white)
                                    .padding(.vertical, 8)
                            } else {
                                Text("Войти")
                                    .fontWeight(.bold)
                                    .padding(.vertical, 8)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(login.isEmpty || password.isEmpty || viewModel.isLinkingLoading)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .navigationTitle("Привязка ЛК")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                focusedField = nil
            }
            .toolbar {
                DismissToolbarItem(.cancel, isDisabled: viewModel.isLinkingLoading) {
                    isPresented = false
                }
            }
            .alert("Ошибка входа", isPresented: $viewModel.showLinkAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(viewModel.linkErrorMessage)
            }
            .interactiveDismissDisabled(viewModel.isLinkingLoading)
        }
    }
}
