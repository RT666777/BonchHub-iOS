import SwiftUI

struct GlobalSearchView: View {
    @Bindable var model: GlobalSearchModel
    let isExpanded: Bool
    let menuFieldFrame: CGRect?
    let onReadyToExpand: () -> Void
    let onOpen: (SearchItem) -> Void
    let onShowAll: (SearchSection) -> Void
    let onSuggest: () -> Void
    let onClose: () -> Void

    @FocusState private var isFieldFocused: Bool
    @State private var showsSpinner = false
    @State private var barFrame: CGRect = .zero

    var body: some View {
        ZStack {
            if isExpanded {
                results
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            } else {
                Color.clear
            }
        }
        .searchTopBar { movingBar }
        .background {
            backdrop
                .ignoresSafeArea()
        }
        .onAppear {
            guard model.consumeFieldFocusRequest() else { return }
            DispatchQueue.main.async { isFieldFocused = true }
        }
        .task(id: model.isLoading) {
            guard model.isLoading else {
                showsSpinner = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            showsSpinner = model.isLoading
        }
    }

    private var backdrop: some View {
        WinterBackdrop(mood: .backdrop)
            .mask { backdropMask }
            .accessibilityHidden(true)
    }

    private var backdropMask: some View {
        let travel = fieldTravel
        let fieldTop = barFrame.minY + (isExpanded ? 0 : travel ?? 0)
        let rowBottom = barFrame.maxY + (travel ?? 0)
        return VStack(spacing: 0) {
            Color.black
                .opacity(isExpanded ? 1 : 0)
                .frame(height: max(0, fieldTop))
            Color.black
                .frame(height: max(0, rowBottom - fieldTop))
                .opacity(travel == nil && !isExpanded ? 0 : 1)
            Color.black
                .opacity(isExpanded ? 1 : 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var movingBar: some View {
        bar
            .offset(y: isExpanded ? 0 : fieldTravel ?? 0)
            .opacity(isExpanded || fieldTravel != nil ? 1 : 0)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                let isFirst = barFrame == .zero
                barFrame = frame
                if isFirst {
                    DispatchQueue.main.async { onReadyToExpand() }
                }
            }
    }

    private var fieldTravel: CGFloat? {
        guard let row = menuFieldFrame, barFrame != .zero else { return nil }
        let fieldMinY = barFrame.minY + Self.barTopPadding
        let fieldMinX = barFrame.minX + Self.barHorizontalPadding
        guard abs(row.minX - fieldMinX) < 1, row.maxY > 0 else { return nil }
        return row.minY - fieldMinY
    }

    static let barTopPadding: CGFloat = 6
    private static let barHorizontalPadding: CGFloat = 16

    private var bar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(isExpanded ? .secondary : .primary)
                    .accessibilityHidden(true)

                TextField("Поиск", text: $model.text)
                    .focused($isFieldFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { isFieldFocused = false }
                    .accessibilityLabel("Поиск")

                if showsSpinner {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Поиск…")
                }

                if !model.text.isEmpty {
                    Button {
                        model.text = ""
                        isFieldFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Стереть")
                }
            }
            .padding(.leading, SearchFieldMetrics.horizontalPadding)
            .padding(.trailing, model.text.isEmpty ? SearchFieldMetrics.horizontalPadding : 6)
            .frame(height: SearchFieldMetrics.height)
            .contentShape(Rectangle())
            .onTapGesture { isFieldFocused = true }
            .searchFieldBackground(isGlass: isExpanded)

            if isExpanded {
                closeButton
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Self.barHorizontalPadding)
        .padding(.top, Self.barTopPadding)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var closeButton: some View {
        if #available(iOS 26.0, *) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .frame(width: SearchFieldMetrics.height, height: SearchFieldMetrics.height)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel("Закрыть поиск")
        } else {
            Button("Отмена", action: close)
        }
    }

    private func close() {
        isFieldFocused = false
        onClose()
    }

    private var results: some View {
        List {
            if let response = model.response {
                responseContent(response)
            } else {
                emptyQueryContent
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .searchResultsBottomEdge()
        .background(
            SearchScrollViewProbe { [weak model] scrollView in
                model?.resultsScrollView = scrollView
            }
            .frame(width: 0, height: 0)
        )
    }

    @ViewBuilder
    private var emptyQueryContent: some View {
        if model.recents.isEmpty {
            Section {
                ForEach(Self.examples, id: \.self) { example in
                    Button {
                        model.text = example
                    } label: {
                        Label {
                            Text(example)
                                .foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            } header: {
                Text("Например")
            }
        } else {
            Section {
                ForEach(model.recents) { item in
                    resultButton(item)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Удалить", role: .destructive) {
                                model.removeRecent(item)
                            }
                        }
                }
            } header: {
                HStack {
                    Text("Недавние")
                    Spacer()
                    Button("Очистить") {
                        model.clearRecents()
                    }
                    .font(.subheadline)
                    .textCase(nil)
                }
            }
        }
    }

    private static let examples = ["уведомления", "зачётка", "вибрация"]

    @ViewBuilder
    private func responseContent(_ response: SearchResponse) -> some View {
        if let correction = response.correction {
            Section {
                Text("Показаны результаты для «\(correction.text)»")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
        }

        if let notice = model.notice {
            noticeSection(notice)
        }

        if let topHit = response.topHit {
            Section {
                resultButton(topHit, isProminent: true)
            } header: {
                Text("Лучшее совпадение")
            }
        }

        ForEach(response.sections) { section in
            Section {
                ForEach(section.items) { item in
                    resultButton(item)
                }
                if section.hasMore {
                    Button {
                        isFieldFocused = false
                        onShowAll(section)
                    } label: {
                        HStack {
                            Text(section.total > section.items.count ? "Показать все (\(section.total))" : "Показать все")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            } header: {
                Text(section.title)
            }
        }

        if !response.partial.isEmpty {
            Section {
                Button("Повторить", action: model.retry)
            } footer: {
                Text("Не загрузилось: \(response.partial.map(Self.title(of:)).joined(separator: ", ")).")
            }
        }

        if response.isEmpty {
            if model.isLoading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    SearchNothingFoundView(query: model.shownQuery)
                        .listRowBackground(Color.clear)
                }
                Section {
                    Button {
                        isFieldFocused = false
                        onSuggest()
                    } label: {
                        Label("Предложить улучшение", systemImage: "info.bubble")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func noticeSection(_ notice: GlobalSearchModel.Notice) -> some View {
        Section {
            Button("Повторить", action: model.retry)
        } footer: {
            switch notice {
            case .offline:
                Text("Нет сети — только разделы и настройки.")
            case .unavailable:
                Text("Люди и сообщения сейчас не ищутся.")
            }
        }
    }

    private func resultButton(_ item: SearchItem, isProminent: Bool = false) -> some View {
        Button {
            isFieldFocused = false
            onOpen(item)
        } label: {
            SearchResultRow(item: item, isProminent: isProminent)
        }
    }

    nonisolated static func title(of section: SearchSectionID) -> String {
        switch section {
        case .settings: return "настройки"
        case .actions: return "действия"
        case .people: return "люди"
        case .tasks: return "задачи"
        case .teachers: return "преподаватели"
        case .group: return "публикации группы"
        case .messages: return "сообщения"
        }
    }
}

private extension View {
    @ViewBuilder
    func searchResultsBottomEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            self
        }
    }

    @ViewBuilder
    func searchTopBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .top, content: bar)
        } else {
            safeAreaInset(edge: .top, spacing: 0) {
                bar().background(.bar)
            }
        }
    }
}
