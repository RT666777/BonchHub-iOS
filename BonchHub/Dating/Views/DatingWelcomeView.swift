import SwiftUI

struct DatingWelcomeView: View {
    enum Kind {
        case create
        case resume
        case signIn
    }

    let kind: Kind
    let transitionNamespace: Namespace.ID
    let onPrimary: () -> Void

    @Environment(\.openDeepLink) private var openDeepLink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                illustration
                    .padding(.top, 12)

                VStack(spacing: 10) {
                    Text("Знакомства в Бонче")
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    Text("С кем сходить на пары, на обед или просто пообщаться.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 8)

                VStack(alignment: .leading, spacing: 18) {
                    point(
                        "person.crop.rectangle.stack",
                        title: "Отдельная анкета",
                        text: "Пара фото и ответы на вопросы. Фото не обязательно с лицом."
                    )
                    point(
                        "heart.text.square",
                        title: "Видно, кто вас лайкнул",
                        text: "И что именно: фото или ответ на вопрос."
                    )
                    point(
                        "bubble.left.and.bubble.right",
                        title: "Переписка — в «Сообщениях»",
                        text: "После взаимного лайка открывается обычный личный чат."
                    )
                }
                .padding(20)
                .background(DatingMetrics.cardFill, in: .rect(cornerRadius: DatingMetrics.cardRadius))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .datingBottomEdge()
        .datingBar(edge: .bottom) {
            primaryButton
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.7).delay(0.3)) {
                appeared = true
            }
        }
    }

    private var illustration: some View {
        let seeds = Array(DatingMockData.seeds.prefix(3)).map(\.candidate.profile)
        return ZStack {
            ForEach(Array(seeds.enumerated()), id: \.element.id) { index, profile in
                let offset = CGFloat(index - 1)
                miniCard(profile)
                    .scaleEffect(index == 1 ? 1 : 0.9)
                    .rotationEffect(.degrees(appeared ? Double(offset) * 10 : 0))
                    .offset(x: appeared ? offset * 104 : 0, y: appeared ? abs(offset) * 18 : 0)
                    .zIndex(index == 1 ? 1 : 0)
            }
        }
        .frame(height: 230)
        .accessibilityHidden(true)
    }

    private func miniCard(_ profile: DatingProfile) -> some View {
        Color.clear
            .frame(width: 136, height: 170)
            .overlay { DatingPhotoView(photo: profile.mainPhoto) }
            .overlay(alignment: .bottomLeading) {
                LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                    .overlay(alignment: .bottomLeading) {
                        Text("\(profile.firstName), \(profile.age)")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(12)
                    }
            }
            .clipShape(.rect(cornerRadius: DatingMetrics.innerRadius))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }

    private func point(_ symbol: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.datingAccent)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch kind {
        case .create, .resume:
            Button(action: onPrimary) {
                Text(kind == .resume ? "Продолжить анкету" : "Создать анкету")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .datingProminentButtonStyle()
            .controlSize(.extraLarge)
            .matchedTransitionSource(id: "wizard", in: transitionNamespace)
        case .signIn:
            VStack(spacing: 8) {
                Button {
                    openDeepLink(DeepLink(destination: .tabRoot(.profile)))
                } label: {
                    Text("Войти")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .datingProminentButtonStyle()
                .controlSize(.extraLarge)
                Text("Знакомства доступны после входа в аккаунт.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
