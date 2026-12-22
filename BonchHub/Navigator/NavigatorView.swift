import SwiftUI
import UIKit

struct NavigatorView: View {
    private enum LoadState {
        case loading
        case ready(CampusContent)
        case failed(String)
    }

    private let initialPlace: MapNode?
    private let onClose: (() -> Void)?

    @State private var state: LoadState
    @State private var screen = NavigatorScreenHandle()
    @State private var campus: Campus

    init(initialDestination: MapNode? = nil, onClose: (() -> Void)? = nil) {
        self.initialPlace = initialDestination
        self.onClose = onClose
        let campus = initialDestination == nil ? NavigatorHistoryStore.shared.campus : .bolshevikov
        _campus = State(initialValue: campus)
        _state = State(initialValue: CampusMapProvider.shared.loadedContent(for: campus).map(LoadState.ready) ?? .loading)
    }

    var body: some View {
        content
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .hidesTabBarAlongsideTransition()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    campusMenu
                }
                if let onClose {
                    DismissToolbarItem(.close) {
                        if let controller = screen.controller {
                            controller.close(then: onClose)
                        } else {
                            onClose()
                        }
                    }
                }
            }
            .task(id: campus) { await load(campus) }
    }

    private var chosenCampus: Binding<Campus> {
        Binding {
            campus
        } set: { newValue in
            campus = newValue
            NavigatorHistoryStore.shared.campus = newValue
        }
    }

    private var campusMenu: some View {
        Menu {
            ForEach(Campus.allCases, id: \.self) { option in
                Toggle(isOn: Binding {
                    campus == option
                } set: { isOn in
                    if isOn { chosenCampus.wrappedValue = option }
                }) {
                    Text(option.title)
                    Text(option.address)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(campus.title)
                    .font(.headline)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Здание: \(campus.title), \(campus.address)")
        .accessibilityHint("Выбрать другое здание")
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView("Загружаем схему здания")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .ready(let campus):
            NavigatorRepresentable(content: campus, initialPlace: initialPlace, screen: screen)
                .id(campus.map.campus)
                .ignoresSafeArea()

        case .failed(let message):
            ContentUnavailableView(
                "Схема недоступна",
                systemImage: "map",
                description: Text(message)
            )
        }
    }

    private func load(_ campus: Campus) async {
        if campus.hasServerOverlay { CampusMapProvider.shared.refreshOverlayIfNeeded() }

        if case .ready = state, let controller = screen.controller {
            guard controller.campus != campus else { return }
            do {
                let content = try await CampusMapProvider.shared.content(for: campus)
                guard campus == self.campus else { return }
                controller.switchCampus(to: content)
            } catch {
                controller.presentError(error.localizedDescription)
            }
            return
        }

        if case .ready(let loaded) = state, loaded.map.campus == campus { return }
        state = .loading
        do {
            let content = try await CampusMapProvider.shared.content(for: campus)
            guard campus == self.campus else { return }
            state = .ready(content)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

private final class NavigatorScreenHandle {
    weak var controller: NavigatorViewController?
}

private struct NavigatorRepresentable: UIViewControllerRepresentable {
    let content: CampusContent
    let initialPlace: MapNode?
    let screen: NavigatorScreenHandle

    func makeUIViewController(context: Context) -> NavigatorViewController {
        let service = CampusMapService(content: content)
        let viewModel = NavigatorViewModel(service: service)

        if let initialPlace {
            viewModel.selectPlace(initialPlace.id)
        }

        let controller = NavigatorViewController(viewModel: viewModel)
        screen.controller = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: NavigatorViewController, context: Context) {
    }
}

