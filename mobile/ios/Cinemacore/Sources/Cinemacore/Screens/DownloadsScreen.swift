import CinemacoreCore
import SwiftUI

/// The download library: one row per title, the queue's health, and its cost.
///
/// A series is a title, not a list of files. Its episodes live behind the show
/// row on ``DownloadShowScreen``, the way a streaming service opens a show
/// before an episode. The library itself is never grouped into headings —
/// sorting is a menu, not a set of sections.
struct DownloadsScreen: View {
    let app: AppModel

    @State private var model: DownloadsModel
    @State private var pendingAction: PendingDownloadAction?
    @State private var confirmsRemoveCompleted = false
    /// The title being watched. Downloads present playback as a full-screen
    /// player rather than a pushed screen: tapping a download must show the
    /// picture immediately, and a player stacked inside the tab can be revealed
    /// only by navigating back to it.
    @State private var playing: PlaybackRequest?
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(app: AppModel) {
        self.app = app
        _model = State(initialValue: DownloadsModel(app: app))
    }

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            VStack(spacing: 0) {
                if !app.isLive { demoNotice }
                if !app.downloads.isEmpty { storageHeader }

                StateView(
                    state: model.state(app.downloads),
                    emptyTitle: "No downloads yet",
                    emptyMessage: emptyMessage,
                    emptyIcon: "arrow.down.circle",
                    retry: { await model.load() }
                ) { rows in
                    library(rows)
                }
            }
        }
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { toolbarItems }
        .task { await model.load() }
        .fullScreenCover(item: $playing) { request in
            PlayerScreen(request: request, app: app)
        }
        .onChange(of: app.downloads) { _, items in model.note(items) }
        .refreshable { await model.load() }
        .confirmationDialog(
            pendingAction?.title ?? "",
            isPresented: pendingConfirmation,
            titleVisibility: .visible
        ) {
            if let pendingAction {
                Button(pendingAction.kind.confirmLabel, role: .destructive) {
                    switch pendingAction.kind {
                    case .cancel: perform(.cancel, on: pendingAction.ids)
                    case .remove: perform(.remove, on: pendingAction.ids)
                    }
                    self.pendingAction = nil
                }
            }
        } message: {
            Text(pendingAction?.message ?? "")
        }
        .confirmationDialog(
            "Remove completed downloads?",
            isPresented: $confirmsRemoveCompleted,
            titleVisibility: .visible
        ) {
            Button("Remove Completed", role: .destructive) {
                Task { await app.removeCompleted() }
            }
        } message: {
            Text("The downloaded files are deleted from this device. This cannot be undone.")
        }
    }

    /// The demo catalog's streams cannot be fetched at all, so saying so before
    /// the user queues work is kinder than letting every item fail in turn.
    private var demoNotice: some View {
        NoticeBanner(
            text: "Demo catalog: .test streams cannot be fetched, so downloads fail. "
                + "Connect a gateway in Settings."
        )
    }

    private var emptyMessage: String {
        "Open a title from Home, Search or your Watchlist and tap Download. "
            + "Episodes and whole seasons can be queued from a series' detail screen."
    }

    // MARK: - Library

    private func library(_ rows: [DownloadsModel.TitleRow]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    titleRow(row)
                    if row.id != rows.last?.id {
                        Rectangle()
                            .fill(theme.separator.color)
                            .frame(height: 0.5)
                            .padding(.leading, 58 + Layout.spacing3 + Layout.spacing4)
                    }
                }
            }
            .padding(.vertical, Layout.spacing2)
        }
    }

    @ViewBuilder
    private func titleRow(_ row: DownloadsModel.TitleRow) -> some View {
        if row.isSeries {
            NavigationLink {
                DownloadShowScreen(app: app, model: model, subjectID: row.subjectID)
            } label: {
                titleRowContent(row, accessory: .chevron)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the downloaded seasons and episodes")
            .contextMenu { rowMenu(row) }
        } else if let item = row.playable, canPlay(item) {
            Button {
                playing = playbackRequest(for: item)
            } label: {
                titleRowContent(row, accessory: .play)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Plays \(row.title)")
            .contextMenu { rowMenu(row) }
        } else {
            Button {
                movieAction(row)
            } label: {
                titleRowContent(row, accessory: accessory(for: row))
            }
            .buttonStyle(.plain)
            .accessibilityHint(movieHint(for: row))
            .contextMenu { rowMenu(row) }
        }
    }

    private func titleRowContent(
        _ row: DownloadsModel.TitleRow,
        accessory: TitleAccessory
    ) -> some View {
        HStack(alignment: .center, spacing: Layout.spacing3) {
            poster(row)

            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(Typography.rowTitle)
                    .foregroundStyle(theme.textPrimary.color)
                    .lineLimit(2)

                Text(statusLine(for: row))
                    .font(Typography.metadata.weight(.medium))
                    .foregroundStyle(statusTint(for: row))
                    .lineLimit(1)

                if showsProgress(row) {
                    progressBar(row.progress, tint: statusTint(for: row))
                        .padding(.top, 4)
                } else if row.failedCount > 0 {
                    Text(failureLine(row))
                        .font(Typography.metadata)
                        .foregroundStyle(theme.textSecondary.color)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: Layout.spacing2)

            trailingControl(accessory)
        }
        .padding(.horizontal, Layout.spacing4)
        .padding(.vertical, Layout.spacing3)
        .frame(minHeight: 102)
        .contentShape(Rectangle())
    }

    /// The poster, with the queue's progress pinned to its bottom edge. The bar
    /// lives on the artwork because that is where the eye already is; a second
    /// progress row under the text would compete with the status line.
    private func poster(_ row: DownloadsModel.TitleRow) -> some View {
        let size = CGSize(width: 58, height: 87)
        return ZStack(alignment: .bottom) {
            RemoteImage(url: posterURL(row.poster))
                .frame(width: size.width, height: size.height)
            if row.status == .downloading || row.status == .paused {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.5)
                        theme.brand.color
                            .frame(width: proxy.size.width * min(max(row.progress, 0), 1))
                    }
                }
                .frame(height: 3)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(BrandGradient.posterPlaceholder(for: theme))
        .clipShape(RoundedRectangle(cornerRadius: Layout.radiusSmall, style: .continuous))
        .accessibilityHidden(true)
    }

    /// What the viewer can do with this title, not a file-manager summary.
    /// A finished download is "Ready to watch"; a series states how much of it
    /// is already on the device.
    private func statusLine(for row: DownloadsModel.TitleRow) -> String {
        let size = row.totalBytes > 0 ? DownloadsModel.sizeText(row.totalBytes) : nil
        if row.isSeries {
            var parts = ["\(row.finishedCount) of \(row.items.count) downloaded"]
            if row.seasonCount > 1 { parts.insert("\(row.seasonCount) seasons", at: 0) }
            if let size { parts.append(size) }
            return parts.joined(separator: " · ")
        }
        switch row.status {
        case .completed:
            return size.map { "Ready to watch · \($0)" } ?? "Ready to watch"
        case .failed:
            return "Download failed"
        case .paused:
            return size.map { "Paused · \($0)" } ?? "Paused"
        case .queued:
            return "Waiting to start"
        case .downloading:
            let percent = "\(Int((row.progress * 100).rounded()))%"
            return size.map { "Downloading · \(percent) · \($0)" } ?? "Downloading · \(percent)"
        }
    }

    private func failureLine(_ row: DownloadsModel.TitleRow) -> String {
        if let failure = row.items.compactMap(\.failure).first(where: { !$0.isEmpty }) {
            return failure
        }
        return row.failedCount == 1 ? "1 episode failed" : "\(row.failedCount) episodes failed"
    }

    private func statusTint(for row: DownloadsModel.TitleRow) -> Color {
        switch row.status {
        case .completed: .green
        // Amber, not brand red: #E50914 is under 4.5:1 on the obsidian
        // background at caption size, and this line is text, not an icon.
        case .failed: theme.accent.color
        case .paused: theme.textSecondary.color
        case .queued, .downloading: theme.textPrimary.color
        }
    }

    private func showsProgress(_ row: DownloadsModel.TitleRow) -> Bool {
        guard !row.isSeries else { return false }
        return row.status == .downloading || row.status == .paused || row.status == .queued
    }

    private func progressBar(_ value: Double, tint: Color) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.separator.color)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 2)
        .animation(reduceMotion ? nil : .linear(duration: 0.25), value: value)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func trailingControl(_ accessory: TitleAccessory) -> some View {
        switch accessory {
        case .chevron:
            Image(systemName: accessory.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.textSecondary.color)
                .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
                .accessibilityHidden(true)
        case .play:
            Image(systemName: accessory.symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.background.color)
                .frame(width: 38, height: 38)
                .background(theme.textPrimary.color, in: Circle())
                .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
                .accessibilityHidden(true)
        case .pause, .retry:
            Image(systemName: accessory.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.textPrimary.color)
                .frame(width: 38, height: 38)
                .background(theme.surfaceElevated.color, in: Circle())
                .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
                .accessibilityHidden(true)
        }
    }

    private func accessory(for row: DownloadsModel.TitleRow) -> TitleAccessory {
        if let item = row.playable, canPlay(item) { return .play }
        if row.failedCount > 0 { return .retry }
        if row.pausedCount > 0 { return .play }
        if row.activeCount > 0 || row.queuedCount > 0 { return .pause }
        return .play
    }

    /// Long-press actions for a whole title, so a row can stay a clean target
    /// instead of carrying a second ellipsis beside its play control.
    @ViewBuilder
    private func rowMenu(_ row: DownloadsModel.TitleRow) -> some View {
        let pausable = row.items.filter { $0.isActive || $0.status == .queued }.map(\.id)
        let resumable = row.items.filter(\.canResume).map(\.id)
        let failed = row.items.filter { $0.status == .failed }.map(\.id)
        let all = row.items.map(\.id)

        if !pausable.isEmpty {
            Button { perform(.pause, on: pausable) } label: {
                Label(row.isSeries ? "Pause Show" : "Pause", systemImage: "pause")
            }
        }
        if !resumable.isEmpty {
            Button { perform(.resume, on: resumable) } label: {
                Label(row.isSeries ? "Resume Show" : "Resume", systemImage: "play")
            }
        }
        if !failed.isEmpty {
            Button {
                Task {
                    for id in failed { await app.retry(id) }
                }
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
            }
        }
        Divider()
        Button(role: .destructive) {
            ask(.remove, ids: all, name: row.title, isShow: row.isSeries)
        } label: {
            Label(row.isSeries ? "Remove Show" : "Remove", systemImage: "trash")
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { sortMenu }
        ToolbarItem(placement: .topBarTrailing) { bulkMenu }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: sortKeyBinding) {
                ForEach(DownloadSortKey.allCases) { key in
                    Text(key.label).tag(key)
                }
            }
            Button {
                Task { await model.setAscending(!app.settings.downloadSortAscending) }
            } label: {
                Label(
                    app.settings.downloadSortAscending ? "Sort Descending" : "Sort Ascending",
                    systemImage: app.settings.downloadSortAscending ? "arrow.down" : "arrow.up"
                )
            }
        } label: {
            icon("arrow.up.arrow.down")
        }
        .accessibilityLabel("Sort downloads")
    }

    private var bulkMenu: some View {
        Menu {
            Button { Task { await app.pauseAll() } } label: { Label("Pause All", systemImage: "pause") }
                .disabled(!hasUnfinished)
            Button { Task { await app.resumeAll() } } label: { Label("Resume All", systemImage: "play") }
                .disabled(!hasResumable)
            Divider()
            Button(role: .destructive) {
                confirmsRemoveCompleted = true
            } label: {
                Label("Remove Completed", systemImage: "trash")
            }
            .disabled(completedCount == 0)
        } label: {
            icon("ellipsis.circle")
        }
        .accessibilityLabel("Download actions")
    }

    // MARK: - Storage

    /// What the library costs and what it can do, above the list. One total is
    /// more useful than loose counters, and the two states answer the questions
    /// a viewer asks: what can I watch now, and what is still arriving.
    private var storageHeader: some View {
        // Titles, not files: the header describes the list below it.
        let ready = Set(app.downloads.filter(\.isFinished).map(\.subjectID)).count
        let moving = Set(
            app.downloads
                .filter { $0.status == .downloading || $0.status == .queued }
                .map(\.subjectID)
        ).count
        let onDisk = DownloadsModel.sizeText(model.bytesOnDisk)
        return HStack(spacing: Layout.spacing4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("On this device")
                    .font(Typography.metadata)
                    .foregroundStyle(theme.textSecondary.color)
                Text(onDisk)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(theme.textPrimary.color)
                    .contentTransition(.numericText())
            }

            Spacer(minLength: 0)

            HStack(spacing: Layout.spacing3) {
                headerMetric(ready, label: "ready", icon: "checkmark.circle.fill", tint: .green)
                if moving > 0 {
                    headerMetric(
                        moving,
                        label: "active",
                        icon: "arrow.down.circle.fill",
                        tint: theme.brand.color
                    )
                }
            }
        }
        .padding(Layout.spacing4)
        .background(
            theme.surface.color,
            in: RoundedRectangle(cornerRadius: Layout.radiusMedium, style: .continuous)
        )
        .padding(.horizontal, Layout.spacing4)
        .padding(.top, Layout.spacing2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(onDisk) on this device, \(ready) ready, \(moving) downloading")
    }

    private func headerMetric(_ count: Int, label: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(tint)
            Text("\(count)")
                .font(Typography.rowTitle)
                .foregroundStyle(theme.textPrimary.color)
                .monospacedDigit()
            Text(label)
                .font(Typography.metadata)
                .foregroundStyle(theme.textSecondary.color)
        }
    }

    // MARK: - Controls

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body)
            .foregroundStyle(theme.textPrimary.color)
            .frame(width: Layout.minimumTarget, height: Layout.minimumTarget)
    }

    private var pendingConfirmation: Binding<Bool> {
        Binding(
            get: { pendingAction != nil },
            set: { if !$0 { pendingAction = nil } }
        )
    }

    private var sortKeyBinding: Binding<DownloadSortKey> {
        Binding(
            get: { app.settings.downloadSortKey },
            set: { value in Task { await model.setSortKey(value) } }
        )
    }

    private var completedCount: Int { app.downloads.filter(\.isFinished).count }
    private var hasUnfinished: Bool {
        app.downloads.contains { $0.status == .downloading || $0.status == .queued }
    }
    private var hasResumable: Bool { app.downloads.contains(where: \.canResume) }

    // MARK: - Running actions

    private func canPlay(_ item: DownloadItem) -> Bool {
        item.isFinished || app.progressiveReadyIDs.contains(item.id)
    }

    private func movieAction(_ row: DownloadsModel.TitleRow) {
        guard let item = row.playable else { return }
        switch item.status {
        case .failed:
            Task { await app.retry(item.id) }
        case .paused:
            Task { await app.resume(item.id) }
        case .downloading, .queued:
            Task { await app.pause(item.id) }
        case .completed:
            break
        }
    }

    private func movieHint(for row: DownloadsModel.TitleRow) -> String {
        switch accessory(for: row) {
        case .play: "Resume \(row.title)"
        case .pause: "Pause \(row.title)"
        case .retry: "Retry \(row.title)"
        case .chevron: "Open \(row.title)"
        }
    }

    private func perform(_ action: BulkAction, on ids: [String]) {
        Task {
            for id in ids {
                switch action {
                case .pause: await app.pause(id)
                case .resume: await app.resume(id)
                case .cancel: await app.cancel(id)
                case .remove: await app.remove(id)
                }
            }
        }
    }

    private func ask(
        _ kind: PendingDownloadAction.Kind,
        ids: [String],
        name: String,
        isShow: Bool
    ) {
        let message: String
        switch kind {
        case .cancel:
            message = "The partial file for \(name) is deleted. Resuming it starts again from the beginning."
        case .remove:
            message = isShow
                ? "Every episode of \(name) and its downloaded file are deleted. This cannot be undone."
                : "\(name) and its downloaded file are deleted. This cannot be undone."
        }
        pendingAction = PendingDownloadAction(
            kind: kind,
            ids: ids,
            title: kind == .cancel ? "Cancel download?" : isShow ? "Remove show?" : "Remove download?",
            message: message
        )
    }

    private func playbackRequest(for item: DownloadItem) -> PlaybackRequest {
        PlaybackRequest(
            subjectID: item.subjectID,
            title: item.title,
            poster: item.poster,
            season: item.season,
            episode: item.episode
        )
    }

    private func posterURL(_ poster: String?) -> URL? {
        guard let poster, !poster.isEmpty else { return nil }
        return URL(string: poster.hasPrefix("//") ? "https:" + poster : poster)
    }
}

/// The trailing glyph on a library row: drill in, or act on a movie.
private enum TitleAccessory {
    case chevron, play, pause, retry

    var symbol: String {
        switch self {
        case .chevron: "chevron.right"
        case .play: "play.fill"
        case .pause: "pause.fill"
        case .retry: "arrow.clockwise"
        }
    }
}

/// A queue-wide mutation that touches every id it is given.
private enum BulkAction {
    case pause, resume, cancel, remove
}

/// A destructive per-item or per-show action awaiting confirmation.
private struct PendingDownloadAction: Identifiable {
    enum Kind {
        case cancel
        case remove

        var confirmLabel: String {
            switch self {
            case .cancel: "Cancel Download"
            case .remove: "Remove"
            }
        }
    }

    let kind: Kind
    let ids: [String]
    let title: String
    let message: String

    var id: String { "\(kind)-\(ids.joined(separator: "-"))" }
}
