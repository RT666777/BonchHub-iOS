import SwiftUI
import UIKit

struct ComparisonDot: View {
    let color: Color

    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 8
    @ScaledMetric(relativeTo: .subheadline) private var capHeight: CGFloat = Self.subheadlineCapHeight

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .alignmentGuide(.firstTextBaseline) { dimensions in
                dimensions[VerticalAlignment.center] + capHeight / 2
            }
            .accessibilityHidden(true)
    }

    private static let subheadlineCapHeight = UIFont.preferredFont(
        forTextStyle: .subheadline,
        compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
    ).capHeight
}

struct ScheduleComparisonButton: View {
    @ObservedObject var store: ScheduleComparisonStore
    let onEditGroups: () -> Void

    @ScaledMetric(relativeTo: .title2) private var dotSize: CGFloat = 7

    var body: some View {
        if store.isActive {
            Menu {
                menuContent
            } label: {
                icon
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Сравнение")
            .accessibilityValue(accessibilityValue)
        } else {
            Button(action: onEditGroups) {
                icon
            }
            .buttonStyle(HapticScaleButtonStyle())
            .accessibilityLabel("Сравнить с другими группами")
        }
    }

    private var icon: some View {
        Image(systemName: store.isActive ? "square.2.layers.3d.fill" : "square.2.layers.3d")
            .font(.title2)
            .foregroundColor(.blue)
            .contentTransition(.symbolEffect(.replace))
            .overlay(alignment: .bottomTrailing) {
                if store.isActive {
                    dots
                        .offset(x: dotSize * 0.6, y: dotSize * 0.4)
                }
            }
    }

    private var dots: some View {
        HStack(spacing: -dotSize * 0.45) {
            ForEach(Array(store.groups.enumerated()), id: \.element.id) { index, group in
                if !store.hiddenGroupIDs.contains(group.group_id) {
                    Circle()
                        .fill(ComparisonPalette.color(index))
                        .frame(width: dotSize, height: dotSize)
                        .padding(1.5)
                        .background(Circle().fill(Color(UIColor.secondarySystemBackground)))
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var menuContent: some View {
        Section("Показывать в расписании") {
            ForEach(Array(store.groups.enumerated()), id: \.element.id) { index, group in
                Toggle(isOn: Binding(
                    get: { !store.hiddenGroupIDs.contains(group.group_id) },
                    set: { _ in store.toggleVisibility(group.group_id) }
                )) {
                    Label {
                        Text(group.group_name)
                        if store.failedGroups.contains(where: { $0.group_id == group.group_id }) {
                            Text("Не загрузилось")
                        }
                    } icon: {
                        Image(uiImage: ComparisonPalette.menuDot(index))
                    }
                }
            }
        }

        Section {
            Button(action: onEditGroups) {
                Label(store.isFull ? "Изменить группы…" : "Добавить группу…", systemImage: store.isFull ? "pencil" : "plus")
            }

            if !store.failedGroups.isEmpty {
                Button {
                    store.retryFailed()
                } label: {
                    Label("Загрузить снова", systemImage: "arrow.clockwise")
                }
            }
        }

        Section {
            Button {
                store.clear()
            } label: {
                Label("Завершить сравнение", systemImage: "xmark")
            }
        }
    }

    private var accessibilityValue: String {
        var parts = [ComparisonTimeline.joined(store.visibleGroups.map(\.group_name))]
        let failed = store.failedGroups.map(\.group_name)
        if !failed.isEmpty {
            parts.append("Не загрузилось: \(ComparisonTimeline.joined(failed))")
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

struct ComparisonFreeScale: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: CGPoint(x: proxy.size.width / 2, y: 1))
                path.addLine(to: CGPoint(x: proxy.size.width / 2, y: max(proxy.size.height - 1, 1)))
            }
            .stroke(Color(.systemGray3), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 4]))
        }
        .accessibilityHidden(true)
    }
}

struct ComparisonDayMarker: View {
    @ObservedObject var store: ScheduleComparisonStore
    let date: Date
    let own: GroupResponse?
    let ownLessons: [Lesson]

    var body: some View {
        let hasWindow = store.timeline(date, own: own, ownLessons: ownLessons)?.windows.isEmpty == false
        Circle()
            .fill(Color.green)
            .frame(width: 5, height: 5)
            .opacity(hasWindow ? 1 : 0)
            .accessibilityHidden(true)
    }
}

struct LessonConcurrentSection: View {
    @ObservedObject var store: ScheduleComparisonStore
    let lesson: Lesson

    var body: some View {
        if let groups = store.concurrent(with: lesson) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Image(systemName: "square.2.layers.3d")
                        .foregroundColor(.blue)
                    Text("В это же время")
                        .font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 14)

                VStack(spacing: 8) {
                    ForEach(groups) { group in
                        tile(group)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
        }
    }

    private func tile(_ group: ComparisonTimeline.Concurrent) -> some View {
        let color = ComparisonPalette.color(store.colorIndex(of: group.groupID))
        return VStack(alignment: .leading, spacing: 8) {
            switch group.state {
            case .loading:
                header(group.groupName) {
                    ProgressView()
                        .controlSize(.small)
                }
            case .failed:
                header(group.groupName) {
                    Label("Не загрузилось", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            case .free:
                header(group.groupName) {
                    ConcurrentChip(text: "Свободна", systemImage: "cup.and.saucer.fill", color: .green)
                }
            case .pairs(let pairs):
                if pairs.allSatisfy(\.isJoint) {
                    header(group.groupName) {
                        ConcurrentChip(text: "Вместе", systemImage: "link", color: color)
                    }
                    .accessibilityLabel("\(group.groupName), совместная пара")
                } else {
                    header(group.groupName) {
                        EmptyView()
                    }
                    ForEach(pairs) { pair in
                        pairLine(pair, color: color)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .background(alignment: .leading) {
            Capsule()
                .fill(color)
                .frame(width: 4)
                .padding(.vertical, 10)
                .padding(.leading, 6)
        }
        .background(
            Color(UIColor.tertiarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private func header<Trailing: View>(_ name: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(name)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            trailing()
        }
    }

    private func pairLine(_ pair: ComparisonTimeline.ConcurrentPair, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if pair.isJoint {
                    ConcurrentChip(text: "Вместе", systemImage: "link", color: color)
                        .padding(.bottom, 4)
                }
                Text(pair.subject)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                if !pair.isSameTime, !pair.time.isEmpty {
                    Text(pair.time)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            if !pair.room.isEmpty {
                Text(pair.room)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

private struct ConcurrentChip: View {
    let text: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
    }
}
