import SwiftUI

enum DatingWizardStep: Int, CaseIterable, Hashable {
    case modes
    case birthDate
    case gender
    case photos
    case prompts
    case about
    case preview

    static func steps(for draft: DatingProfileDraft) -> [DatingWizardStep] {
        allCases.filter { $0 != .gender || DatingRules.needsGender(draft) }
    }

    var title: String {
        switch self {
        case .modes: return "Что вы ищете?"
        case .birthDate: return "Когда у вас день рождения?"
        case .gender: return "Пол и кого показывать"
        case .photos: return "Добавьте фото"
        case .prompts: return "Ответьте на вопросы"
        case .about: return "Интересы и пара слов о себе"
        case .preview: return "Так вас увидят"
        }
    }

    var subtitle: String {
        switch self {
        case .modes: return "Можно отметить несколько — поменять потом тоже можно."
        case .birthDate: return "Возраст будет на анкете."
        case .gender: return "Нужно только для режима «Отношения»."
        case .photos: return "Хотя бы одно. Не обязательно с лицом."
        case .prompts: return "До трёх. Лайкают чаще всего именно ответы."
        case .about: return "Можно пропустить и дописать позже."
        case .preview: return "Проверьте анкету перед публикацией."
        }
    }

    var isOptional: Bool {
        self == .prompts || self == .about
    }
}

@MainActor
@Observable
final class DatingWizardModel {
    var isPublishing = false
    var errorText: String?
    var progressTop: CGFloat = 0
    var lastAdvance = Date.distantPast
    var leaving: DatingWizardStep?
}

struct DatingWizardView: View {
    @State private var store = DatingStore.shared
    @State private var model = DatingWizardModel()
    @State private var path: [DatingWizardStep]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let store = DatingStore.shared
        let steps = DatingWizardStep.steps(for: store.wizardDraft)
        let saved = DatingWizardStep(rawValue: store.wizardStep) ?? .modes
        let resumed = steps.first { $0.rawValue >= saved.rawValue } ?? .modes
        _path = State(initialValue: steps.filter { $0 != steps.first && $0.rawValue <= resumed.rawValue })
    }

    private var steps: [DatingWizardStep] { DatingWizardStep.steps(for: store.wizardDraft) }
    private var step: DatingWizardStep { path.last ?? steps.first ?? .modes }
    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        NavigationStack(path: $path) {
            page(steps.first ?? .modes)
                .navigationDestination(for: DatingWizardStep.self) { step in
                    page(step)
                }
        }
        .overlay(alignment: .top) {
            DatingWizardProgress(value: Double(index + 1), total: Double(steps.count))
                .accessibilityLabel("Шаг \(index + 1) из \(steps.count)")
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: index)
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: steps.count)
                .offset(y: model.progressTop)
                .opacity(model.progressTop > 0 ? 1 : 0)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                .transaction { $0.disablesAnimations = false }
        }
        .overlay(alignment: .bottom) {
            DatingWizardButton(
                title: primaryTitle,
                isSkipping: isSkipping,
                isBusy: model.isPublishing,
                isEnabled: canAdvance
            ) {
                Task { await advance() }
            }
            .transaction { $0.disablesAnimations = false }
        }
        .environment(model)
        .tint(.datingAccent)
        .interactiveDismissDisabled(model.isPublishing)
        .onChange(of: path) { _, path in
            store.wizardStep = (path.last ?? .modes).rawValue
            model.errorText = nil
        }
    }

    private func page(_ step: DatingWizardStep) -> some View {
        DatingWizardPage(step: step, onClose: { dismiss() })
    }

    private var isSkipping: Bool {
        let draft = store.wizardDraft
        switch step {
        case .prompts: return draft.answers.isEmpty
        case .about: return draft.about.isEmpty && draft.interestIDs.isEmpty
        default: return false
        }
    }

    private var primaryTitle: String {
        if model.isPublishing { return "Публикуем…" }
        if isSkipping { return "Пропустить" }
        return step == .preview ? "Опубликовать" : "Далее"
    }

    private var canAdvance: Bool {
        let draft = store.wizardDraft
        switch step {
        case .modes: return !draft.modes.isEmpty
        case .birthDate: return draft.birthDate != nil
        case .gender: return draft.gender != nil && draft.audience != nil
        case .photos: return !draft.photos.isEmpty
        case .prompts:
            return draft.answers.allSatisfy { !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        case .about: return true
        case .preview: return DatingRules.canPublish(draft)
        }
    }

    private func advance() async {
        guard !model.isPublishing, Date().timeIntervalSince(model.lastAdvance) > 0.4 else { return }
        model.errorText = nil
        guard step == .preview else {
            guard let next = steps.firstIndex(of: step).map({ $0 + 1 }), next < steps.count else { return }
            model.lastAdvance = Date()
            let target = steps[next]
            guard !reduceMotion else {
                path.append(target)
                return
            }
            withAnimation(.easeOut(duration: 0.16)) { model.leaving = step }
            try? await Task.sleep(for: .milliseconds(160))
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { path.append(target) }
            try? await Task.sleep(for: .milliseconds(50))
            model.leaving = nil
            return
        }
        model.isPublishing = true
        do {
            try await store.publish(store.wizardDraft)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { store.showPublished() }
            try? await Task.sleep(for: .milliseconds(150))
            dismiss()
        } catch {
            model.isPublishing = false
            withAnimation(.smooth(duration: 0.3)) {
                model.errorText = DatingStore.message(for: error)
            }
        }
    }
}

private struct DatingWizardProgress: View {
    let value: Double
    let total: Double

    var body: some View {
        ProgressView(value: min(value, total), total: max(total, 1))
            .tint(.datingAccent)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
    }
}

private struct DatingWizardButton: View {
    let title: String
    var isSkipping = false
    var isBusy = false
    var isEnabled = true
    var action: () -> Void = { }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isBusy {
                    ProgressView()
                        .tint(.white)
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
                Text(title)
                    .contentTransition(.interpolate)
            }
            .font(.headline)
            .foregroundStyle(isSkipping ? Color.datingAccent : isEnabled ? Color.white : Color(UIColor.tertiaryLabel))
            .frame(maxWidth: .infinity, minHeight: 24)
        }
        .datingProminentButtonStyle()
        .tint(isSkipping ? Color(UIColor.tertiarySystemFill) : Color.datingAccent)
        .controlSize(.extraLarge)
        .disabled(!isEnabled)
        .allowsHitTesting(!isBusy)
        .animation(.smooth(duration: 0.3), value: title)
        .animation(.smooth(duration: 0.3), value: isSkipping)
        .animation(.smooth(duration: 0.3), value: isEnabled)
        .animation(.smooth(duration: 0.3), value: isBusy)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

private struct DatingWizardPage: View {
    let step: DatingWizardStep
    let onClose: () -> Void

    @State private var store = DatingStore.shared
    @State private var appeared = false
    @Environment(DatingWizardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFirst: Bool { DatingWizardStep.steps(for: store.wizardDraft).first == step }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(step.title)
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .modifier(entrance(0))
                    Text(step.subtitle)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .modifier(entrance(1))
                }
                content
                    .modifier(entrance(2))
                if step == .preview, let errorText = model.errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .opacity(model.leaving == step ? 0 : 1)
        }
        .scrollDismissesKeyboard(.interactively)
        .datingBottomEdge()
        .winterBackground()
        .datingBar(edge: .top, barBackground: false) {
            DatingWizardProgress(value: 0, total: 1).hidden()
        }
        .datingBar(edge: .bottom) {
            DatingWizardButton(title: "Далее").hidden()
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.safeAreaInsets.top
        } action: { top in
            if top > 0, abs(top - model.progressTop) > 0.5 { model.progressTop = top }
        }
        .navigationTitle("Анкета")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: isFirst ? .cancellationAction : .topBarTrailing) {
                DatingCloseButton(action: onClose)
                    .accessibilityHint("Черновик сохранится")
            }
        }
        .onAppear {
            Task { appeared = true }
        }
    }

    private func entrance(_ order: Int) -> DatingWizardEntrance {
        DatingWizardEntrance(order: order, shown: appeared, reduceMotion: reduceMotion)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .modes:
            DatingModesField(modes: $store.wizardDraft.modes)
        case .birthDate:
            DatingBirthDateField(birthDate: $store.wizardDraft.birthDate)
        case .gender:
            DatingGenderField(gender: $store.wizardDraft.gender, audience: $store.wizardDraft.audience)
        case .photos:
            DatingPhotoGrid(photos: $store.wizardDraft.photos)
        case .prompts:
            DatingPromptsField(answers: $store.wizardDraft.answers)
        case .about:
            VStack(alignment: .leading, spacing: 28) {
                DatingAboutField(about: $store.wizardDraft.about)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Интересы").font(.title3.bold())
                    Text("Общие с вами интересы подсвечиваются на чужих анкетах.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                DatingInterestsField(interestIDs: $store.wizardDraft.interestIDs)
            }
        case .preview:
            DatingProfileCard(profile: store.preview(of: store.wizardDraft))
        }
    }
}

private struct DatingWizardEntrance: ViewModifier {
    let order: Int
    let shown: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .animation(
                reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.45).delay(0.1 + Double(order) * 0.07),
                value: shown
            )
    }
}
