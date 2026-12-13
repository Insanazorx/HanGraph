import HanGraphCore
import SwiftUI

struct SearchScreen: View {
    let model: AppModel
    var onSelect: ((EntrySummary) -> Void)?

    @State private var query = ""
    @State private var scope: SearchScope = .all
    @State private var entries: [EntrySummary] = []
    @State private var recent: [EntrySummary] = []
    @State private var completed: Request?
    @State private var searchIssue = false

    private struct Request: Equatable {
        let text: String
        let scope: SearchScope
    }

    private var request: Request {
        Request(text: query.trimmingCharacters(in: .whitespacesAndNewlines), scope: scope)
    }

    var body: some View {
        List {
            if request.text.isEmpty {
                if !recent.isEmpty {
                    Section("History") { rows(recent) }
                }
            } else {
                rows(entries)
            }
        }
        .dictionaryList()
        .overlay {
            if completed == request, !query.isEmpty, entries.isEmpty {
                EmptyState(title: searchIssue ? "Search unavailable" : "No results", icon: "magnifyingglass")
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Hanzi, reading, meaning")
        .searchScopes($scope, activation: .onTextEntry) {
            Text("All").tag(SearchScope.all)
            Text("Chars").tag(SearchScope.characters)
            Text("Words").tag(SearchScope.words)
        }
        .task(id: request) {
            let current = request
            if current.text.isEmpty {
                entries = []
                completed = nil
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(130))
                let found = try await model.dictionary.search(current.text, scope: current.scope)
                try Task.checkCancellation()
                entries = found
                searchIssue = false
                completed = current
            } catch is CancellationError {
            } catch {
                entries = []
                searchIssue = true
                completed = current
                model.report(error)
            }
        }
        .task(id: model.revision) {
            guard onSelect == nil else { return }
            do {
                let ids = try await model.user.history()
                recent = try await model.dictionary.summaries(Array(ids.prefix(12)))
            } catch { model.report(error) }
        }
    }

    @ViewBuilder
    private func rows(_ values: [EntrySummary]) -> some View {
        ForEach(values) { entry in
            if let onSelect {
                Button { onSelect(entry) } label: { ResultRow(entry: entry) }
            } else {
                NavigationLink(value: DictionaryRoute.entry(entry.id)) { ResultRow(entry: entry) }
            }
        }
    }
}

struct CharacterIndex: View {
    let model: AppModel
    @State private var bands: [CharacterBand] = []
    @State private var frequencySource: Source?

    var body: some View {
        List {
            NavigationLink(value: DictionaryRoute.phonetics(nil)) {
                Label("Phonetic Components", systemImage: "square.grid.3x3")
            }
            .accessibilityIdentifier("phoneticComponents")
            Section("Mandarin frequency") {
                ForEach(bands) { band in
                    HStack(spacing: 8) {
                        NavigationLink(value: DictionaryRoute.characters(.mandarin(band))) {
                            Text(band.title)
                                .font(.body.monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("characterRange-\(band.lowerRank)")
                        BandReviewButton(model: model, band: band)
                    }
                    .listRowInsets(EdgeInsets(top: 1, leading: Theme.inset, bottom: 1, trailing: 6))
                }
            }
            if let frequencySource {
                NavigationLink("SUBTLEX-CH", value: DictionaryRoute.sources(ids: [frequencySource.id]))
                    .foregroundStyle(.secondary)
            }
        }
        .dictionaryList()
        .navigationTitle("Chars")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink("Jōyō", value: DictionaryRoute.characters(.joyo))
            }
        }
        .task {
            do {
                bands = try await model.dictionary.characterBands()
                frequencySource = try await model.dictionary.sources().first { $0.id == "subtlex-ch" }
            } catch { model.report(error) }
        }
    }
}

extension CharacterBand {
    var title: String { "\(lowerRank)–\(upperRank)" }
}

private struct BandReviewButton: View {
    let model: AppModel
    let band: CharacterBand
    @State private var reviewing = false

    var body: some View {
        Button { reviewing = true } label: {
            Image(systemName: "play.fill")
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Review") + Text(" " + band.title))
        .accessibilityIdentifier("reviewBand-\(band.lowerRank)")
        .fullScreenCover(isPresented: $reviewing) {
            ReviewSession(model: model, target: .frequency(band)).tint(Theme.accent)
        }
    }
}

struct CharacterGrid: View {
    enum Repertoire: Hashable {
        case mandarin(CharacterBand), joyo

        var title: Text {
            switch self {
            case let .mandarin(band): Text(band.title)
            case .joyo: Text("Jōyō")
            }
        }
    }

    let model: AppModel
    let repertoire: Repertoire
    @State private var entries: [EntrySummary] = []
    @State private var more = true
    private let pageSize = 150

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                CharacterTiles(entries: entries)
                if more && !entries.isEmpty {
                    ProgressView().frame(height: 44).task(id: entries.count) { await loadMore() }
                }
            }
        }
        .background(Theme.page)
        .navigationTitle(repertoire.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if case let .mandarin(band) = repertoire {
                ToolbarItem(placement: .topBarTrailing) {
                    BandReviewButton(model: model, band: band)
                }
            }
        }
        .task {
            if entries.isEmpty { await loadMore() }
        }
    }

    private func loadMore() async {
        guard more else { return }
        let offset = entries.count
        do {
            let batch: [EntrySummary]
            switch repertoire {
            case let .mandarin(band):
                batch = try await model.dictionary.characters(in: band, offset: offset, limit: pageSize)
            case .joyo:
                batch = try await model.dictionary.characters(joyoOnly: true, offset: offset, limit: pageSize)
            }
            guard entries.count == offset, !Task.isCancelled else { return }
            entries += batch
            more = batch.count == pageSize
        } catch {
            more = false
            model.report(error)
        }
    }
}

struct CharacterTiles: View {
    let entries: [EntrySummary]
    var showPinyin = false
    var remove: ((EntrySummary) -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var glyphSize = 33.0

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: typeSize.isAccessibilitySize ? 3 : 5)
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(entries) { entry in
                NavigationLink(value: DictionaryRoute.entry(entry.id)) {
                    VStack(spacing: 2) {
                        Text(entry.glyph)
                            .font(.system(size: glyphSize, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.35)
                        if showPinyin {
                            Text(entry.preview)
                                .font(.caption).foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.center)
                                .lineLimit(2).minimumScaleFactor(0.8)
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(maxWidth: .infinity, minHeight: max(67, glyphSize + 26))
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(Text(showPinyin ? "" : entry.preview))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if let remove {
                        Button("Delete", systemImage: "trash", role: .destructive) { remove(entry) }
                    }
                }
            }
        }
    }
}

struct PhoneticComponentsScreen: View {
    let model: AppModel
    let component: String?
    @State private var groups: [PhoneticGroup] = []
    @State private var query = ""
    @State private var loaded = false

    var body: some View {
        Group {
            if component == nil {
                results.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                                   prompt: "Component, Hanzi or Pinyin")
            } else {
                results
            }
        }
        .navigationTitle("Phonetic Components")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            NavigationLink(value: DictionaryRoute.sources(ids: ["mmh"])) {
                Label("Sources", systemImage: "info.circle")
            }
        }
        .task {
            guard !loaded else { return }
            do {
                groups = try await model.dictionary.phoneticGroups(component: component)
                loaded = true
            } catch { model.report(error) }
        }
    }

    private var results: some View {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = key.isEmpty ? groups : groups.filter { $0.matches(key) }
        return ScrollView {
            LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(filtered) { group in
                    Section {
                        CharacterTiles(entries: group.characters, showPinyin: true)
                            .padding(.vertical, 6)
                    } header: {
                        HStack(spacing: 10) {
                            Text(group.component).font(.title3.bold())
                            Text(group.pinyin).foregroundStyle(Theme.accent)
                            Spacer()
                            Text(group.characters.count, format: .number).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, Theme.inset)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("component-\(group.component)")
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if !loaded { ProgressView() }
            else if filtered.isEmpty { EmptyState(title: "No results", icon: "magnifyingglass") }
        }
    }
}
