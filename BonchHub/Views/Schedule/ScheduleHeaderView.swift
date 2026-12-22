import SwiftUI

struct ScheduleHeaderView: View {
    let weekCaption: ScheduleWeekCaption
    let currentDate: Date
    let onDateSelected: (Date) -> Void
    
    let currentGroupName: String?
    let currentGroupId: String?
    let availableGroups: [FacultyGroupsResponse]
    let favoriteGroups: [GroupResponse]
    let recentGroups: [GroupResponse]
    let onGroupSelected: (GroupResponse) -> Void
    let onFavoriteToggled: (GroupResponse) -> Void

    @Binding var isGroupSelectionPresented: Bool
    let isGroupSelected: Bool

    @State private var isCalendarPresented = false
    @State private var tempDate = Date()

    @Binding var isChangesPresented: Bool
    @Binding var layout: ScheduleLayout
    let comparison: ScheduleComparisonStore
    @State private var isComparisonPickerPresented = false
    
    @AppStorage("isAnimationsEnabled") private var isAnimationsEnabled: Bool = true
    @State private var hasAppeared = ScheduleViewModel.hasShownHeaderEntranceAnimation
    @State private var currentDisplayedCaption: ScheduleWeekCaption?
    @State private var previousDisplayedCaption: ScheduleWeekCaption?
    @State private var currentDateRangeOpacity = 1.0
    @State private var previousDateRangeOpacity = 0.0
    @State private var dateRangeAnimationTask: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 10) {
                    Button(action: {
                        isGroupSelectionPresented = true
                    }) {
                        Text(currentGroupName ?? "Расписание")
                            .font(.system(size: 34, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundColor(.primary)
                    }
                    .buttonStyle(HapticScaleButtonStyle())
                    
                    Button(action: {
                        isGroupSelectionPresented = true
                    }) {
                        Image(systemName: "person.2.fill")
                            .font(.title2)
                            .foregroundColor(.blue)
                            .offset(y: currentGroupName != nil ? 0 : 3)
                    }
                    .buttonStyle(HapticScaleButtonStyle())
                    
                    Button(action: {
                        isChangesPresented = true
                    }) {
                        Image(systemName: "receipt")
                            .font(.title2)
                            .foregroundColor(.blue)
                    }
                    .buttonStyle(HapticScaleButtonStyle())

                    layoutToggle

                    if isGroupSelected {
                        ScheduleComparisonButton(store: comparison) {
                            isComparisonPickerPresented = true
                        }
                    }
                }
                
                Button(action: {
                    tempDate = currentDate
                    isCalendarPresented = true
                }) {
                    HStack(spacing: 4) {
                        ZStack(alignment: .leading) {
                            if let previousDisplayedCaption {
                                ScheduleWeekCaptionText(caption: previousDisplayedCaption)
                                    .opacity(previousDateRangeOpacity)
                            }

                            if let currentDisplayedCaption {
                                ScheduleWeekCaptionText(caption: currentDisplayedCaption)
                                    .opacity(currentDateRangeOpacity)
                            }
                        }
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(.secondary)
                        .layoutPriority(-1)

                        Image(systemName: "chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(HapticScaleButtonStyle())
                .accessibilityLabel(weekCaption.accessibilityLabel)
                .accessibilityHint("Выбрать неделю")
            }
            .offset(x: hasAppeared ? 0 : -30)
            .opacity(hasAppeared ? 1 : 0)
            .onAppear {
                currentDisplayedCaption = weekCaption
                
                if !hasAppeared {
                    if isAnimationsEnabled {
                        withAnimation(.easeOut(duration: 0.6)) {
                            hasAppeared = true
                        }
                    } else {
                        hasAppeared = true
                    }
                    ScheduleViewModel.hasShownHeaderEntranceAnimation = true
                }
            }
            .onChange(of: weekCaption) { _, newValue in
                animateCaptionChange(to: newValue)
            }
            .onDisappear {
                dateRangeAnimationTask?.cancel()
            }
            
            Spacer()
            
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 15)
        .sheet(isPresented: $isChangesPresented) {
            ScheduleChangesView(groupId: currentGroupId)
                .presentationDetents([.medium, .large])
                .presentationBackground(.thinMaterial)
        }
        .sheet(isPresented: $isCalendarPresented) {
            NavigationStack {
                VStack {
                    DatePicker(
                        "Выберите дату",
                        selection: $tempDate,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .padding()
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    
                    Spacer()
                }
                .navigationTitle("Выбор недели")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    DismissToolbarItem(.cancel, besidePrimaryAction: true) {
                        isCalendarPresented = false
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Выбрать") {
                            onDateSelected(tempDate)
                            isCalendarPresented = false
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $isGroupSelectionPresented) {
            GroupPickerView(
                availableGroups: availableGroups,
                favoriteGroups: favoriteGroups,
                recentGroups: recentGroups,
                currentGroupId: currentGroupId,
                isGroupSelected: isGroupSelected,
                onGroupSelected: onGroupSelected,
                onFavoriteToggled: onFavoriteToggled,
                comparison: comparison
            )
        }
        .sheet(isPresented: $isComparisonPickerPresented) {
            GroupPickerView(
                availableGroups: availableGroups,
                favoriteGroups: favoriteGroups,
                recentGroups: recentGroups,
                currentGroupId: currentGroupId,
                isGroupSelected: isGroupSelected,
                onGroupSelected: { _ in },
                onFavoriteToggled: onFavoriteToggled,
                comparison: comparison,
                isComparing: true
            )
        }
    }
    
    private var layoutToggle: some View {
        let isWeek = layout == .week

        return Button {
            withAnimation(isAnimationsEnabled ? .easeInOut(duration: 0.2) : nil) {
                layout = isWeek ? .day : .week
            }
        } label: {
            Image(systemName: isWeek ? "square.grid.3x2.fill" : "square.grid.3x2")
                .font(.title2)
                .foregroundColor(.blue)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(HapticScaleButtonStyle())
        .accessibilityLabel("Расписание на неделю")
        .accessibilityValue(isWeek ? "Включено" : "Выключено")
        .accessibilityAddTraits(.isToggle)
    }

    private func animateCaptionChange(to newValue: ScheduleWeekCaption) {
        guard currentDisplayedCaption != newValue else { return }
        
        dateRangeAnimationTask?.cancel()
        
        guard isAnimationsEnabled else {
            previousDisplayedCaption = nil
            currentDisplayedCaption = newValue
            currentDateRangeOpacity = 1
            previousDateRangeOpacity = 0
            return
        }
        
        dateRangeAnimationTask = Task { @MainActor in
            previousDisplayedCaption = currentDisplayedCaption
            previousDateRangeOpacity = 1
            currentDisplayedCaption = newValue
            currentDateRangeOpacity = 0
            
            withAnimation(.easeInOut(duration: 0.25)) {
                previousDateRangeOpacity = 0
                currentDateRangeOpacity = 1
            }
            
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            
            previousDisplayedCaption = nil
        }
    }
}
