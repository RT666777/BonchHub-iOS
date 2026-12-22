import SwiftUI

struct ScheduleRoomDetailItem: View {
    let room: String
    var title: String = "Аудитория"
    var occupancy: RoomOccupancyContext?

    init(room: String, title: String = "Аудитория", occupancy: RoomOccupancyContext? = nil) {
        self.room = room
        self.title = title
        self.occupancy = occupancy
    }

    var body: some View {
        let rooms = RoomOccupancyRooms.physical(in: room)
        if let occupancy, !rooms.isEmpty {
            NavigationLink {
                RoomDayView(rooms: rooms, context: occupancy)
            } label: {
                item(isLinked: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(DetailItemLinkButtonStyle())
            .accessibilityHint("Показывает, кто занимает аудиторию в течение дня")
        } else {
            ScheduleRoomMapLink(room: room) {
                item(isLinked: true)
                    .contentShape(Rectangle())
            } unlinked: {
                item(isLinked: false)
            }
            .buttonStyle(DetailItemLinkButtonStyle())
        }
    }

    private func item(isLinked: Bool) -> some View {
        CompactDetailItem(
            icon: "mappin.and.ellipse",
            color: .red,
            title: title,
            value: room.formattedRoom,
            showsDisclosureIndicator: isLinked
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ScheduleRoomMapLink<Linked: View, Unlinked: View>: View {
    let room: String
    @ViewBuilder let linked: () -> Linked
    @ViewBuilder let unlinked: () -> Unlinked

    @State private var mappedRoom: MapNode?
    @State private var isShowingMap = false

    init(
        room: String,
        @ViewBuilder linked: @escaping () -> Linked,
        @ViewBuilder unlinked: @escaping () -> Unlinked
    ) {
        self.room = room
        self.linked = linked
        self.unlinked = unlinked
        _mappedRoom = State(initialValue: CampusMapProvider.shared.loadedNode(forScheduleRoom: room))
    }

    var body: some View {
        content
            .task(id: room) {
                let node = await CampusMapProvider.shared.node(forScheduleRoom: room)
                guard node != mappedRoom else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    mappedRoom = node
                }
            }
            .fullScreenCover(isPresented: $isShowingMap) {
                mapScreen
            }
    }

    @ViewBuilder
    private var content: some View {
        if mappedRoom != nil {
            Button {
                HapticManager.shared.impact(.light)
                isShowingMap = true
            } label: {
                linked()
            }
            .accessibilityHint("Показывает аудиторию на схеме корпуса")
        } else {
            unlinked()
        }
    }

    private var mapScreen: some View {
        NavigationStack {
            NavigatorView(initialDestination: mappedRoom) {
                isShowingMap = false
            }
        }
    }
}

extension ScheduleRoomMapLink where Unlinked == EmptyView {
    init(room: String, @ViewBuilder linked: @escaping () -> Linked) {
        self.init(room: room, linked: linked, unlinked: { EmptyView() })
    }
}
