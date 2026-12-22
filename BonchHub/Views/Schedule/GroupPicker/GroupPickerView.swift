import SwiftUI

struct GroupPickerView: View {
    let availableGroups: [FacultyGroupsResponse]
    let favoriteGroups: [GroupResponse]
    let recentGroups: [GroupResponse]
    let currentGroupId: String?
    let isGroupSelected: Bool
    let onGroupSelected: (GroupResponse) -> Void
    let onFavoriteToggled: (GroupResponse) -> Void
    @ObservedObject var comparison: ScheduleComparisonStore
    var isComparing = false

    @Environment(\.dismiss) private var dismiss
    @AppStorage("isAnimationsEnabled") private var isAnimationsEnabled: Bool = true
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            GroupPickerList(
                state: GroupPickerViewController.State(
                    availableGroups: availableGroups,
                    favoriteGroups: favoriteGroups,
                    recentGroups: recentGroups,
                    currentGroupID: currentGroupId,
                    comparedGroupIDs: comparison.groups.map(\.group_id),
                    comparisonLimit: ScheduleComparisonStore.limit,
                    isComparing: isComparing,
                    searchText: searchText
                ),
                animatesChanges: isAnimationsEnabled,
                onSelectGroup: { group in
                    onGroupSelected(group)
                    dismiss()
                },
                onToggleFavorite: onFavoriteToggled,
                onToggleComparison: { group in
                    if comparison.contains(group.group_id) {
                        comparison.remove(group.group_id)
                    } else if isComparing {
                        comparison.add(group)
                    } else {
                        comparison.add(group)
                        dismiss()
                    }
                }
            )
            .ignoresSafeArea()
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск группы")
            .navigationTitle(isComparing ? "Сравнить с группами" : "Выберите группу")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(!isGroupSelected)
            .toolbar {
                if isGroupSelected || isComparing {
                    DismissToolbarItem(.close) {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct GroupPickerList: UIViewControllerRepresentable {
    let state: GroupPickerViewController.State
    let animatesChanges: Bool
    let onSelectGroup: (GroupResponse) -> Void
    let onToggleFavorite: (GroupResponse) -> Void
    let onToggleComparison: (GroupResponse) -> Void

    func makeUIViewController(context: Context) -> GroupPickerViewController {
        let controller = GroupPickerViewController()
        apply(to: controller)
        return controller
    }

    func updateUIViewController(_ controller: GroupPickerViewController, context: Context) {
        apply(to: controller)
    }

    private func apply(to controller: GroupPickerViewController) {
        controller.onSelectGroup = onSelectGroup
        controller.onToggleFavorite = onToggleFavorite
        controller.onToggleComparison = onToggleComparison
        controller.animatesChanges = animatesChanges
        controller.apply(state: state)
    }
}
