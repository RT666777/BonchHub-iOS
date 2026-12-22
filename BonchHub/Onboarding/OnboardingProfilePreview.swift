import SwiftUI
import UIKit

struct OnboardingProfilePreview: View {
    let model: OnboardingProfileSetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingPreviewStatusBar()

            UniversityCardView(
                name: model.displayName,
                role: StudentCardRole.resolve(model.profile.roles.first?.name),
                group: groupName,
                idNumber: StudentCardID.numericId(from: model.profile.lastUserId),
                avatarURL: model.profile.avatarUrl,
                statusEmojiURL: model.profile.statusEmoji,
                badges: model.profile.badges
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)

            infoSection
                .padding(.horizontal, 16)
                .padding(.top, 16)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemGroupedBackground))
        .animation(.smooth(duration: 0.35), value: model.isPublic)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var infoSection: some View {
        ZStack {
            if model.isPublic {
                ProfileInfoRow(title: "Имя пользователя") {
                    Text(usernameValue)
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(hasUsername ? Color.accentColor : Color.secondary)
                        .lineLimit(1)
                }
                .transition(.onboardingBlurFade)
            } else {
                ProfileInfoRow(title: "Профиль скрыт") {
                    Label("Виден только собеседникам", systemImage: "lock.fill")
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .transition(.onboardingBlurFade)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var hasUsername: Bool {
        !Username.normalized(model.username).isEmpty
    }

    private var usernameValue: String {
        hasUsername ? Username.display(model.username) : "Не выбрано"
    }

    private var groupName: String? {
        let stored = UserDefaults.standard.string(forKey: "selectedGroupName")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }
}

struct OnboardingPreviewStatusBar: View {
    private static let statusBarHeight: CGFloat = 62

    var body: some View {
        HStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 110)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Image(systemName: "cellularbars")
                Image(systemName: "wifi")
                Image(systemName: "battery.100percent")
                    .font(.system(size: 17, weight: .regular))
            }
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 110)
        }
        .padding(.horizontal, 12)
        .frame(height: Self.statusBarHeight)
        .foregroundStyle(.primary)
    }
}
