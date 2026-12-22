import Combine
import SwiftUI
import UIKit

struct PresenceDot: View {
    let userId: String
    var diameter: CGFloat = 12
    var ringColor: Color

    @StateObject private var observation: PresenceOnlineObservation

    init(userId: String, diameter: CGFloat = 12, ringColor: Color) {
        self.userId = userId
        self.diameter = diameter
        self.ringColor = ringColor
        _observation = StateObject(wrappedValue: PresenceOnlineObservation(userId: userId))
    }

    var body: some View {
        Circle()
            .fill(PresenceStyle.onlineGreen)
            .frame(width: diameter, height: diameter)
            .overlay(
                Circle().stroke(ringColor, lineWidth: max(1.5, diameter * 0.16))
            )
            .opacity(observation.isOnline ? 1 : 0)
            .animation(PresenceMotion.swiftUI, value: observation.isOnline)
            .onAppear { PresenceStore.shared.retain(userId) }
            .onDisappear { PresenceStore.shared.release(userId) }
    }
}

@MainActor
final class PresenceOnlineObservation: ObservableObject {
    @Published private(set) var isOnline: Bool
    private var cancellable: AnyCancellable?

    init(userId: String) {
        let store = PresenceStore.shared
        isOnline = store.presence(for: userId)?.online == true
        cancellable = store.presencePublisher(for: userId)
            .map { $0?.online == true }
            .removeDuplicates()
            .sink { [weak self] isOnline in
                guard let self, self.isOnline != isOnline else { return }
                self.isOnline = isOnline
            }
    }
}

struct PresenceStatusText: View {
    let userId: String
    var font: UIFont = .systemFont(ofSize: 12, weight: .medium)
    var onlineColor: Color = PresenceStyle.onlineGreen
    var offlineColor: Color
    var dotDiameter: CGFloat = 7

    @ObservedObject private var store = PresenceStore.shared

    var body: some View {
        let presence = store.presence(for: userId)
        let isOnline = presence?.online == true
        let text = PresenceFormatter.statusText(for: presence)
        let color = isOnline ? onlineColor : offlineColor

        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let text {
                Circle()
                    .fill(color)
                    .frame(width: dotDiameter, height: dotDiameter)
                    .alignmentGuide(.firstTextBaseline) { dimensions in
                        dimensions[VerticalAlignment.center] + dotBaselineOffset
                    }
                Text(text)
                    .font(Font(font))
                    .foregroundStyle(color)
                    .lineLimit(1)
            }
        }
        .onAppear { store.retain(userId) }
        .onDisappear { store.release(userId) }
    }

    private var dotBaselineOffset: CGFloat { font.xHeight / 2 }
}

extension View {
    func presenceDot(
        userId: String?,
        diameter: CGFloat = 12,
        ringColor: Color
    ) -> some View {
        overlay(alignment: .bottomTrailing) {
            if let userId, !userId.isEmpty {
                PresenceDot(userId: userId, diameter: diameter, ringColor: ringColor)
                    .id(userId)
            }
        }
    }
}
