import Combine
import SwiftUI

struct ReportSheet: View {
    let context: ReportContext
    var onSuccess: ((CreateReportResponse) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isDescriptionFocused: Bool
    @StateObject private var viewModel = ReportFormViewModel()

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text("Причина жалобы"),
                    footer: Text(context.footerText)
                ) {
                    ZStack(alignment: .topLeading) {
                        if viewModel.description.isEmpty {
                            Text(context.descriptionPlaceholder)
                                .foregroundColor(Color(UIColor.placeholderText))
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }

                        TextEditor(text: $viewModel.description)
                            .frame(minHeight: 140)
                            .focused($isDescriptionFocused)
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task {
                            await submit()
                        }
                    } label: {
                        HStack {
                            Spacer()

                            if viewModel.isSubmitting {
                                ProgressView()
                            } else {
                                Text("Отправить жалобу")
                                    .fontWeight(.semibold)
                            }

                            Spacer()
                        }
                    }
                    .disabled(!viewModel.canSubmit)
                }
            }
            .navigationTitle("Пожаловаться")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .dismissesKeyboardOnTap($isDescriptionFocused)
            .toolbar {
                DismissToolbarItem(.cancel, isDisabled: viewModel.isSubmitting) {
                    dismiss()
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    isDescriptionFocused = true
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @MainActor
    private func submit() async {
        do {
            let response = try await viewModel.submit(context: context)
            onSuccess?(response)
            dismiss()
        } catch {
        }
    }
}

@MainActor
final class ReportFormViewModel: ObservableObject {
    @Published var description = ""
    @Published private(set) var isSubmitting = false
    @Published private(set) var errorMessage: String?

    private let service: ReportService

    var canSubmit: Bool {
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
    }

    init(service: ReportService? = nil) {
        self.service = service ?? ReportService.shared
    }

    func submit(context: ReportContext) async throws -> CreateReportResponse {
        guard canSubmit else {
            errorMessage = "Укажите причину жалобы."
            throw APIClientError.unsupported("Укажите причину жалобы.")
        }

        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let response = try await service.createReport(context: context, description: description)
            description = ""
            return response
        } catch let apiError as APIClientError {
            errorMessage = apiError.errorDescription ?? "Попробуйте позже."
            throw apiError
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }
}

#Preview {
    ReportSheet(
        context: ReportContext(
            subject: "Жалоба на сообщение",
            locationType: "message",
            locationId: "123",
            metadata: ["screen": .string("chat")]
        )
    )
}
