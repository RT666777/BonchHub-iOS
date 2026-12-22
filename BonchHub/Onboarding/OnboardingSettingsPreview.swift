import SwiftUI

struct OnboardingSettingsPreview: View {
    let model: OnboardingSettingsModel
    @ObservedObject private var profile: ProfileViewModel

    init(model: OnboardingSettingsModel) {
        self.model = model
        self.profile = model.profile
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OnboardingPreviewStatusBar()

            Spacer(minLength: 0)

            UniversityCardView(
                name: profile.formattedName,
                role: StudentCardRole.resolve(profile.roles.first?.name),
                group: groupName,
                idNumber: StudentCardID.numericId(from: profile.lastUserId),
                avatarURL: profile.avatarUrl,
                statusEmojiURL: profile.statusEmoji,
                badges: profile.badges
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)

            visibilitySection
                .padding(.horizontal, 16)
                .padding(.top, 16)

            settingsSection
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 21 + 64 + 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            OnboardingTabBarPreview(tabs: tabs, selection: .profile)
                .padding(.horizontal, 21)
                .padding(.bottom, 21)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .animation(.smooth(duration: 0.45), value: model.showsPublicProfile)
        .animation(.spring(duration: 0.5, bounce: 0.25), value: model.showsFeedTab)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var visibilitySection: some View {
        ZStack {
            if model.showsPublicProfile {
                ProfileInfoRow(title: "Публичный профиль") {
                    Label(publicValue, systemImage: "globe")
                        .font(ProfileInfoMetrics.valueFont)
                        .foregroundStyle(Color.accentColor)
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

    private var publicValue: String {
        let username = profile.username.map(Username.normalized) ?? ""
        return username.isEmpty ? "Виден в поиске" : Username.display(username)
    }

    private var settingsSection: some View {
        VStack(spacing: 0) {
            settingsRow(icon: "bell.badge.fill", color: .red, title: "Настройки уведомлений")
            settingsSeparator
            settingsRow(icon: "hand.raised.fill", color: .gray, title: "Приватность")
            settingsSeparator
            settingsRow(icon: "gearshape.fill", color: .orange, title: "Приложение")
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func settingsRow(icon: String, color: Color, title: String) -> some View {
        HStack(spacing: 12) {
            TGIconBox(icon: icon, color: color)
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var settingsSeparator: some View {
        Rectangle()
            .fill(Color(uiColor: .separator))
            .frame(height: 0.5)
            .padding(.leading, 16 + 28 + 12)
    }

    private var tabs: [AppTab] {
        let stored = UserDefaults.standard.string(forKey: TabOrder.storageKey) ?? ""
        return TabOrder.decode(stored).filter { tab in
            tab != .feed || model.showsFeedTab
        }
    }

    private var groupName: String? {
        let stored = UserDefaults.standard.string(forKey: "selectedGroupName")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }
}

private struct OnboardingTabBarPreview: View {
    let tabs: [AppTab]
    let selection: AppTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                item(tab)
                    .transition(
                        .scale(scale: 0.4)
                            .combined(with: .onboardingBlurFade)
                    )
            }
        }
        .padding(4)
        .frame(height: 64)
        .background { background }
    }

    private func item(_ tab: AppTab) -> some View {
        let isSelected = tab == selection
        return VStack(spacing: 3) {
            Image(systemName: tab.systemImage)
                .font(.system(size: 20, weight: .medium))
                .frame(height: 26)
            Text(tab.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? Color.blue : Color.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if isSelected {
                Capsule().fill(.black.opacity(0.06))
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: .capsule)
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
        } else {
            Capsule()
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.1), radius: 16, y: 6)
        }
    }
}
