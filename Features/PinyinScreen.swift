import HanGraphCore
import SwiftUI

struct PinyinScreen: View {
    let model: AppModel
    @AppStorage("pinyinChartScope") private var storedScope = Data()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool
    @State private var chart: PinyinChart?
    @State private var lists: [SavedList] = []
    @State private var bands: [CharacterBand] = []
    @State private var showScope = false
    @State private var membershipCharacter: PinyinCharacter?
    @State private var query = ""
    @State private var initial: String?
    @State private var final: String?
    @ScaledMetric(relativeTo: .title2) private var glyphSize = 31.0

    private struct LoadRequest: Equatable {
        let scope: Set<PinyinCollection>
        let revision: Int
    }

    private var selection: Set<PinyinCollection> {
        (try? JSONDecoder().decode(Set<PinyinCollection>.self, from: storedScope)) ?? []
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var parsed: PinyinQuery? { searching ? PinyinQuery(query) : nil }

    var body: some View {
        let request = LoadRequest(scope: selection, revision: model.revision)
        let search = parsed
        let browsed = initial.flatMap { initial in final.map { PinyinSyllable(initial: initial, final: $0) } }
        let syllable = searching ? search?.syllable : browsed
        let currentInitial = search?.syllable.initial ?? initial

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                scopeButton
                searchField
                choices(PinyinSyllable.initials, label: "Initials", prefix: "initial",
                        selected: currentInitial, enabled: Set((chart?.available ?? [:]).keys)) { value in
                    if value != initial { final = nil }
                    initial = value
                    stopSearch()
                }
                choices(chart?.finals ?? PinyinSyllable.finals, label: "Finals", prefix: "final",
                        selected: syllable?.final,
                        enabled: currentInitial.flatMap { chart?.available[$0] } ?? []) { value in
                    initial = currentInitial
                    final = value
                    stopSearch()
                }
                Divider()
                if let chart, let syllable {
                    results(chart, syllable: syllable, tone: search?.tone)
                } else if let chart {
                    Text(chart.characterCount == 0 ? "No characters in scope"
                         : searching ? "No results" : "Choose an initial and final")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Theme.inset)
            .padding(.vertical, 12)
        }
        .background(Theme.page)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Pinyin Chart")
        .task(id: request) { await loadScope(request.scope) }
        .sheet(isPresented: $showScope) {
            PinyinScopeSheet(selection: Binding(get: { selection }, set: saveScope), lists: lists, bands: bands)
        }
        .sheet(item: $membershipCharacter) { character in
            MembershipSheet(model: model, entry: character.id)
        }
    }

    private var scopeButton: some View {
        Button {
            searchFocused = false
            showScope = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease")
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                scopeTitle.foregroundStyle(.primary)
                Spacer(minLength: 0)
                if let chart {
                    (chart.characterCount == 1 ? Text("1 character") : Text("\(chart.characterCount) characters"))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("pinyinScopeCount")
                } else {
                    ProgressView()
                }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pinyinScope")
    }

    private var scopeTitle: Text {
        if selection.isEmpty { return Text("All Characters") }
        if selection.count == 1, let item = selection.first {
            return item.title(lists: lists, bands: bands)
        }
        return Text("\(selection.count) collections")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search Pinyin", text: $query)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("pinyinQuery")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Label("Clear Search", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, query.isEmpty ? 10 : 0)
        .frame(minHeight: 44)
        .background(.quaternary, in: .rect(cornerRadius: 10))
    }

    private func choices(
        _ values: [String], label: LocalizedStringKey, prefix: String, selected: String?, enabled: Set<String>,
        action: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 72 : 42), spacing: 5)]
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(values, id: \.self) { value in
                    let active = enabled.contains(value)
                    let isSelected = active && selected == value
                    Button {
                        action(value)
                    } label: {
                        Text(verbatim: value.isEmpty ? "∅" : value)
                            .font(.subheadline.weight(.medium))
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(isSelected ? (colorScheme == .dark ? Color.black : .white)
                                             : active ? Color.primary : Color.secondary)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8).fill(Theme.accent)
                                } else if active {
                                    RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                                }
                            }
                            .opacity(active ? 1 : 0.55)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!active)
                    .accessibilityLabel(value.isEmpty ? Text("Zero initial") : Text(verbatim: value))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("pinyin-\(prefix)-\(value.isEmpty ? "zero" : value)")
                }
            }
        }
    }

    private func results(_ chart: PinyinChart, syllable: PinyinSyllable, tone: PinyinTone?) -> some View {
        let groups = chart.matches(syllable, tone: tone)
        let count = Set(groups.values.flatMap { $0.map(\.id) }).count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: syllable.spelling).font(.title3.weight(.semibold))
                Spacer()
                (count == 1 ? Text("1 match") : Text("\(count) matches"))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("pinyinMatchCount")
            }
            ForEach(tone.map { [$0] } ?? PinyinTone.allCases, id: \.self) { tone in
                toneSection(tone, characters: groups[tone, default: []])
            }
        }
    }

    private func toneSection(_ tone: PinyinTone, characters: [PinyinCharacter]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tone.title).font(.subheadline.weight(.medium)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(characters.count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("pinyinTone-\(tone.rawValue)")
            if !characters.isEmpty {
                let columns = [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 88 : 56), spacing: 5)]
                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(characters) { character in
                        NavigationLink(value: DictionaryRoute.entry(character.id)) {
                            Text(verbatim: character.glyph)
                                .font(.system(size: glyphSize, weight: .medium))
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, minHeight: max(54, glyphSize + 14))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Add to List", systemImage: "text.badge.plus") { membershipCharacter = character }
                        }
                        .accessibilityAction(named: Text("Add to List")) { membershipCharacter = character }
                        .accessibilityIdentifier("pinyinCharacter-\(tone.rawValue)-\(character.id)")
                    }
                }
            }
        }
    }

    private func stopSearch() {
        query = ""
        searchFocused = false
    }

    private func saveScope(_ choices: Set<PinyinCollection>) {
        guard choices != selection, let value = try? JSONEncoder().encode(choices) else { return }
        chart = nil
        storedScope = value
    }

    private func loadScope(_ requested: Set<PinyinCollection>) async {
        do {
            let currentLists = try await model.user.lists()
            let currentBands = try await model.dictionary.characterBands()
            let listsByID = Set(currentLists.map(\.id))
            let bandsByRank = Dictionary(uniqueKeysWithValues: currentBands.map { ($0.lowerRank, $0) })
            let valid = requested.filter { item in
                switch item {
                case .saved(let id): listsByID.contains(id)
                case .frequency(let rank): bandsByRank[rank] != nil
                default: true
                }
            }
            if valid != requested {
                try Task.checkCancellation()
                saveScope(valid)
                return
            }

            var scope = PinyinScope()
            let savedIDs = valid.compactMap { item -> String? in
                if case .saved(let id) = item { return id }
                return nil
            }
            scope.entries = try await model.user.entries(inAnyOf: Set(savedIDs))
            if valid.contains(.knownJapanese) {
                scope.entries.formUnion(try await model.user.knownJapanese())
            }
            scope.joyo = valid.contains(.joyo)
            scope.joyoMandarin = valid.contains(.joyoMandarin)
            scope.frequency = valid.compactMap { item in
                guard case .frequency(let rank) = item, let band = bandsByRank[rank] else { return nil }
                return band.lowerRank...band.upperRank
            }
            let nextChart = try await model.dictionary.pinyinChart(in: valid.isEmpty ? nil : scope)
            try Task.checkCancellation()
            lists = currentLists
            bands = currentBands
            chart = nextChart
            if let initial, let finals = nextChart.available[initial] {
                if let final, !finals.contains(final) { self.final = nil }
            } else {
                initial = nil
                final = nil
            }
        } catch {
            model.report(error)
        }
    }
}

private struct PinyinScopeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: Set<PinyinCollection>
    let lists: [SavedList]
    let bands: [CharacterBand]

    var body: some View {
        NavigationStack {
            List {
                row(Text("All Characters"), checked: selection.isEmpty) { selection = [] }
                    .accessibilityIdentifier("pinyinScope-all")
                Section("Collections") {
                    option(.joyo, id: "joyo")
                    option(.joyoMandarin, id: "joyoMandarin")
                    option(.knownJapanese, id: "knownJapanese")
                }
                if !lists.isEmpty {
                    Section("Study Lists") {
                        ForEach(lists) { list in option(.saved(list.id), id: "saved-\(list.id)") }
                    }
                }
                if !bands.isEmpty {
                    Section("Mandarin frequency") {
                        ForEach(bands) { band in option(.frequency(band.lowerRank), id: "frequency-\(band.lowerRank)") }
                    }
                }
            }
            .dictionaryList()
            .navigationTitle("Scope")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }

    private func option(_ item: PinyinCollection, id: String) -> some View {
        let checked = selection.contains(item)
        return row(item.title(lists: lists, bands: bands), checked: checked) {
            if checked { selection.remove(item) } else { selection.insert(item) }
        }
        .accessibilityIdentifier("pinyinScope-\(id)")
    }

    private func row(_ title: Text, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                title.foregroundStyle(.primary)
                Spacer()
                if checked { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

private extension PinyinCollection {
    func title(lists: [SavedList], bands: [CharacterBand]) -> Text {
        switch self {
        case .saved(let id): lists.first { $0.id == id }?.title ?? Text("Lists")
        case .joyo: Text("Jōyō")
        case .joyoMandarin: ListDetail.Kind.joyoMandarin.title
        case .knownJapanese: ListDetail.Kind.knownJapanese.title
        case .frequency(let rank):
            if let band = bands.first(where: { $0.lowerRank == rank }) {
                Text(verbatim: "\(band.lowerRank)–\(band.upperRank)")
            } else {
                Text("Mandarin frequency")
            }
        }
    }
}

private extension PinyinTone {
    var title: LocalizedStringKey {
        switch self {
        case .first: "Tone 1"
        case .second: "Tone 2"
        case .third: "Tone 3"
        case .fourth: "Tone 4"
        case .neutral: "Neutral Tone"
        }
    }
}
