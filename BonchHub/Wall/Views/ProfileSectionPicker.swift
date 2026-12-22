import SwiftUI

enum ProfileSection: CaseIterable {
    case profile
    case wall

    var page: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    var title: String {
        switch self {
        case .profile: "Профиль"
        case .wall: "Стена"
        }
    }

    init(page: Int) {
        let all = Self.allCases
        self = all[min(max(page, 0), all.count - 1)]
    }
}

struct ProfileSectionPicker: View {
    @Binding var selection: ProfileSection

    var body: some View {
        Picker("Раздел профиля", selection: $selection) {
            ForEach(ProfileSection.allCases, id: \.self) { section in
                Text(section.title).tag(section)
            }
        }
        .labelsHidden()
        .profileSectionPickerStyle()
    }
}

private extension View {
    @ViewBuilder
    func profileSectionPickerStyle() -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            pickerStyle(.tabs)
        } else {
            pickerStyle(.segmented)
        }
        #else
        pickerStyle(.segmented)
        #endif
    }
}
