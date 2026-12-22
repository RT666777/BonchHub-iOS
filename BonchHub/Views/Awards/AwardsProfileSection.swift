import SwiftUI
import UIKit

struct AwardsProfileSection: View {
    let subject: AwardsSubject

    static let previewLimit = 6

    @ObservedObject private var store = AwardsStore.shared
    @State private var anchor = AwardsPresentationAnchor()
    @State private var gridWidth: CGFloat = 0

    var body: some View {
        let awards = store.awards(for: subject)
        let shownAwards = Array(awards.prefix(Self.previewLimit))
        if !awards.isEmpty {
            Section {
                AwardsGridRepresentable(
                    shownAwards: shownAwards,
                    allAwards: awards,
                    subject: subject,
                    anchor: anchor
                )
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { gridWidth = $0 }
                .padding(.horizontal, 4)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                header(count: awards.count)
                    .padding(.horizontal, headerInset(itemCount: shownAwards.count))
            }
        }
    }

    private func headerInset(itemCount: Int) -> CGFloat {
        guard gridWidth > 0 else { return 0 }
        return AwardsGridLayout(width: gridWidth).leadingInset(itemCount: itemCount)
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Награды")
            Text("\(count)")
                .foregroundStyle(.tertiary)
                .accessibilityLabel(RussianPlural.counted(count, "награда", "награды", "наград"))
            Spacer()
            if count > Self.previewLimit {
                Button("Все") {
                    HapticManager.shared.impact(.light)
                    AwardsPresenter.presentGallery(subject: subject, from: anchor.view)
                }
                .textCase(nil)
                .accessibilityLabel("Все награды")
            }
        }
    }
}

private struct AwardsGridRepresentable: UIViewRepresentable {
    let shownAwards: [UserAward]
    let allAwards: [UserAward]
    let subject: AwardsSubject
    let anchor: AwardsPresentationAnchor

    func makeUIView(context: Context) -> AwardsGridView {
        let gridView = AwardsGridView()
        anchor.view = gridView
        return gridView
    }

    func updateUIView(_ gridView: AwardsGridView, context: Context) {
        let subject = subject
        let allAwards = allAwards
        gridView.configure(awards: shownAwards, showsOwnerMarks: subject.audience == .owner)
        gridView.onSelect = { [weak gridView] award in
            AwardsPresenter.presentDetail(
                awards: allAwards,
                selectedAwardId: award.id,
                subject: subject,
                from: gridView
            )
        }
        gridView.menuProvider = subject.audience == .owner
            ? { [weak gridView] award in AwardOwnerMenu.make(for: award, ownerId: subject.userId, anchor: gridView) }
            : nil
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AwardsGridView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}

final class AwardsPresentationAnchor {
    weak var view: UIView?
}
