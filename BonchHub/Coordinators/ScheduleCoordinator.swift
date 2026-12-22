import SwiftUI
import Combine

@MainActor
class ScheduleCoordinator: ObservableObject {
    @Published var viewModel: ScheduleViewModel

    private let clock = ContinuousClock()
    private var lastScrollToCurrentDay: ContinuousClock.Instant?
    
    init(viewModel: ScheduleViewModel? = nil) {
        self.viewModel = viewModel ?? ScheduleViewModel()
    }
    
    func start() -> some View {
        ScheduleTabRoot(viewModel: viewModel)
    }
    
    func scrollToCurrentDay() {
        let now = clock.now
        if let lastScrollToCurrentDay, lastScrollToCurrentDay.duration(to: now) <= .milliseconds(500) {
            return
        }

        lastScrollToCurrentDay = now
        viewModel.resetToCurrentDate()
    }
    
    func showScheduleChanges() {
        viewModel.isChangesPresented = true
    }
}
