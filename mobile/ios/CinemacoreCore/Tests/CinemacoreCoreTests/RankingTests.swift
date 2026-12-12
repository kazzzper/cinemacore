import Testing
@testable import CinemacoreCore

@MainActor
@Suite("Ranking and trending")
struct RankingTests {
    private func page(_ category: String, count: Int = 2) -> Ranking {
        Ranking(
            category: category,
            categories: [
                RankingCategory(id: "all", title: "Trending"),
                RankingCategory(id: "top", title: "TOP 100"),
            ],
            items: (1...count).map { Subject(id: "\(category)-\($0)", title: "Title \($0)") }
        )
    }

    @Test("The first answer names the default chip")
    func firstLoadSelectsTheSourceDefault() async {
        let repository = MockCatalogRepository()
        repository.setRankings(.success(page("all")))
        let model = RankingViewModel(repository: repository)

        await model.load()

        #expect(model.selected == "all")
        #expect(model.categories.count == 2)
        #expect(repository.rankingsCalls.count == 1)
        #expect(repository.rankingsCalls.first?.category == "")
    }

    @Test("A chip sends its own id")
    func selectingAChipRequestsIt() async {
        let repository = MockCatalogRepository()
        repository.setRankings(.success(page("all")))
        let model = RankingViewModel(repository: repository)
        await model.load()

        repository.setRankings(.success(page("top")))
        await model.select("top")

        #expect(model.selected == "top")
        #expect(repository.rankingsCalls.last?.category == "top")
        guard case .loaded(let ranking) = model.state else {
            Issue.record("wanted a loaded page, got \(model.state)")
            return
        }
        #expect(ranking.category == "top")
    }

    @Test("An empty page is an answer, not an error")
    func emptyPageIsEmpty() async {
        let repository = MockCatalogRepository()
        repository.setRankings(.success(Ranking(category: "all")))
        let model = RankingViewModel(repository: repository)

        await model.load()

        guard case .empty = model.state else {
            Issue.record("an empty page must read as empty, got \(model.state)")
            return
        }
    }

    @Test("Trending words load once and a failure hides the block")
    func trendingIsLazyAndOptional() async {
        let repository = MockCatalogRepository()
        repository.setHotSearches(.success(["Dune", "Oppenheimer"]))
        let search = SearchViewModel(repository: repository)

        await search.loadTrending()
        await search.loadTrending()

        #expect(search.hotWords == ["Dune", "Oppenheimer"])
        #expect(repository.hotCallCount == 1)

        let failing = MockCatalogRepository()
        failing.setHotSearches(.failure(.offline))
        let offline = SearchViewModel(repository: failing)
        await offline.loadTrending()
        #expect(offline.hotWords.isEmpty)
    }
}
