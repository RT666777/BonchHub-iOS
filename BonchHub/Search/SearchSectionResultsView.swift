import SwiftUI

struct SearchSectionRoute: Hashable {
    let query: String
    let section: SearchSectionID
    let title: String
    let usesServer: Bool
    let viewer: Viewer

    struct Viewer: Hashable {
        let hasUniversityAccount: Bool
    }
}

struct SearchSectionResultsView: View {
    let route: SearchSectionRoute
    let onOpen: (SearchItem) -> Void

    @State private var items: [SearchItem] = []
    @State private var nextCursor: String?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasLoaded = false
    @State private var generation = 0

    private var pageSize: Int { route.section == .messages ? 20 : 50 }

    var body: some View {
        List {
            if !items.isEmpty {
                Section {
                    ForEach(items) { item in
                        Button {
                            onOpen(item)
                        } label: {
                            SearchResultRow(item: item)
                        }
                        .onAppear {
                            if item.id == items.last?.id { loadMoreIfNeeded() }
                        }
                    }
                    if isLoading {
                        progressRow
                    }
                }
            } else if isLoading || !hasLoaded {
                progressRow
            } else if errorMessage == nil {
                SearchNothingFoundView(query: route.query)
                    .listRowBackground(Color.clear)
            }

            if let errorMessage {
                Section {
                    Button("Повторить") {
                        if items.isEmpty { reload() } else { loadMoreIfNeeded() }
                    }
                } footer: {
                    Text(errorMessage)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !hasLoaded else { return }
            await load(cursor: nil, generation: generation)
        }
        .refreshable {
            guard route.usesServer else { return }
            generation += 1
            items = []
            nextCursor = nil
            await load(cursor: nil, generation: generation)
        }
    }

    private var progressRow: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .listRowBackground(Color.clear)
    }

    private func reload() {
        generation += 1
        let generation = self.generation
        Task { await load(cursor: nil, generation: generation) }
    }

    private func loadMoreIfNeeded() {
        guard route.usesServer, !isLoading, let nextCursor else { return }
        let generation = self.generation
        Task { await load(cursor: nextCursor, generation: generation) }
    }

    private func load(cursor: String?, generation: Int) async {
        guard route.usesServer else {
            items = LocalSearchCatalog.shared.allItems(
                route.query,
                section: route.section,
                viewer: LocalSearchCatalog.Viewer(
                    hasUniversityAccount: route.viewer.hasUniversityAccount
                )
            )
            hasLoaded = true
            return
        }

        isLoading = true
        errorMessage = nil
        defer {
            if generation == self.generation { isLoading = false }
        }
        do {
            let response = try await SearchService.search(
                route.query,
                scope: route.section,
                limit: pageSize,
                cursor: cursor
            )
            guard generation == self.generation else { return }
            let section = response.sections.first { $0.id == route.section }
            let fresh = section?.items ?? []
            if cursor == nil {
                items = fresh
            } else {
                let known = Set(items.map(\.id))
                items.append(contentsOf: fresh.filter { !known.contains($0.id) })
            }
            nextCursor = route.section == .messages ? section?.nextCursor : nil
            hasLoaded = true
        } catch {
            guard generation == self.generation, !error.isCancellation else { return }
            hasLoaded = true
            errorMessage = (error as? URLError) != nil
                ? "Нет соединения. Проверьте интернет и попробуйте ещё раз."
                : "Не удалось загрузить. Попробуйте ещё раз."
        }
    }
}
