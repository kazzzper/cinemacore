import SwiftUI
import CinemacoreCore

/// The source's own ranked list, drawn as numbered rows.
///
/// The rank is the point of the screen, so it is the largest element on the row
/// and the poster sits against it rather than above it: a grid of equal posters
/// would throw the ordering away.
struct RankingScreen: View {
    let app: AppModel

    @State private var model: RankingViewModel
    @State private var builtGeneration: Int
    @Environment(\.theme) private var theme

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: RankingViewModel(repository: app.repository))
        _builtGeneration = State(initialValue: app.repositoryGeneration)
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            StateView(
                state: model.state,
                loading: .spinner,
                emptyTitle: "No ranking yet",
                emptyMessage: "The source has not published a list for this category.",
                emptyIcon: "chart.bar.fill",
                retry: { await model.load() }
            ) { ranking in
                VStack(spacing: 0) {
                    chips
                    ScrollView {
                        LazyVStack(spacing: Layout.spacing2) {
                            ForEach(Array(ranking.items.enumerated()), id: \.element.id) { index, subject in
                                NavigationLink(value: Route.detail(subject)) {
                                    RankingRow(rank: index + 1, subject: subject)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Layout.spacing4)
                        .padding(.vertical, Layout.spacing3)
                    }
                }
            }
        }
        .navigationTitle(model.categories.first { $0.id == model.selected }?.title ?? "Top today")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        // A source switch changes what "top" means; the old rows belong to the
        // source that is no longer in use.
        .onChange(of: app.repositoryGeneration) { _, generation in
            guard generation != builtGeneration else { return }
            builtGeneration = generation
            model = RankingViewModel(repository: app.repository)
            Task { await model.load() }
        }
    }

    private func chip(_ category: RankingCategory) -> some View {
        let selected = category.id == model.selected
        return Button {
            Task { await model.select(category.id) }
        } label: {
            Text(category.title)
                .font(Typography.metadata.weight(.semibold))
                .foregroundStyle(selected ? theme.background.color : theme.textPrimary.color)
                .padding(.horizontal, Layout.spacing3)
                .frame(minHeight: Layout.minimumTarget)
                .background(
                    Capsule().fill(selected ? theme.brand.color : theme.surfaceElevated.color)
                )
        }
        .buttonStyle(.plain)
        // The selected chip is a state, not only a colour: colour alone would
        // leave a screen reader with two identical-looking choices.
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    /// Chips sit on their own line under the bar so they stay reachable while
    /// the list scrolls.
    @ViewBuilder
    private var chips: some View {
        if model.categories.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: Layout.spacing2) {
                    ForEach(model.categories) { category in
                        chip(category)
                    }
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, Layout.spacing2)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// One numbered row. The numeral is drawn behind the poster's left edge with
/// low opacity, so the order reads at a glance without a second column.
private struct RankingRow: View {
    let rank: Int
    let subject: Subject

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Layout.spacing3) {
            ZStack(alignment: .leading) {
                Text("\(rank)")
                    .font(.system(size: 84, weight: .black, design: .default))
                    .foregroundStyle(theme.textPrimary.color.opacity(0.14))
                    .frame(width: 74, alignment: .leading)
                    .accessibilityHidden(true)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                PosterView(subject: subject, width: 86)
                    .padding(.leading, 34)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(subject.title)
                    .font(Typography.body.weight(.semibold))
                    .foregroundStyle(theme.textPrimary.color)
                    .lineLimit(2)
                Text(metadata)
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Rank \(rank), \(subject.title)")
    }

    /// Only the parts that exist: an empty separator is worse than one line.
    private var metadata: String {
        var parts: [String] = []
        if let year = subject.year { parts.append(String(year)) }
        if let genre = subject.genres.first { parts.append(genre) }
        if let rating = subject.rating { parts.append(String(format: "%.1f", rating)) }
        return parts.joined(separator: " · ")
    }
}
