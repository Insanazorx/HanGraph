import HanGraphCore
import SwiftUI

struct EntryScreen: View {
    let id: String
    let model: AppModel

    @State private var detail: EntryDetail?
    @State private var words: [EntrySummary] = []
    @State private var wordCharacters: [WordCharacter] = []
    @State private var memberships: Set<String> = []
    @State private var known = false
    @State private var loaded = false
    @State private var addToList = false
    @State private var editNote = false
    @State private var note = ""
    @State private var exampleCharacter: String?
    @State private var savingExample: SentenceExample?
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize = 58.0

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if loaded {
                EmptyState(title: "Entry unavailable", icon: "character.book.closed")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(detail.map { Text($0.entry.glyph) } ?? Text("Entry"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $exampleCharacter) { character in
            EntryScreen(id: character, model: model)
        }
        .toolbar {
            if let detail {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let included = !memberships.contains(SavedList.favorites)
                        update { try await model.user.setMembership(SavedList.favorites, entry: id, included: included) }
                    } label: {
                        Label(memberships.contains(SavedList.favorites) ? "Remove favorite" : "Favorite",
                              systemImage: memberships.contains(SavedList.favorites) ? "bookmark.fill" : "bookmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Note", systemImage: "note.text") { editNote = true }
                        if detail.entry.kind == .character && (!detail.readings(for: .on).isEmpty || detail.entry.isJoyo) {
                            Button(known ? "Unmark Known JP" : "Known JP", systemImage: "checkmark.circle") {
                                let newValue = !known
                                update { try await model.user.setKnownJapanese(id, known: newValue) }
                            }
                        }
                    } label: {
                        Label("Entry actions", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .task(id: id) {
            do {
                let loadedDetail = try await model.dictionary.detail(id)
                detail = loadedDetail
                loaded = true
                guard let loadedDetail else { return }
                try await model.user.recordVisit(id)
                model.changed()
                if loadedDetail.entry.kind == .character {
                    words = try await model.dictionary.compounds(for: id, limit: 8)
                } else if loadedDetail.entry.isHanziWord {
                    wordCharacters = try await model.dictionary.wordCharacters(for: id)
                }
            } catch {
                loaded = true
                model.report(error)
            }
        }
        .task(id: model.revision) { await refreshUser() }
        .onDisappear { model.mandarinSpeech.stop() }
        .sheet(isPresented: $addToList) { MembershipSheet(model: model, entry: id) }
        .sheet(item: $savingExample) { example in
            MembershipSheet(model: model, entry: example.id, example: example)
        }
        .sheet(isPresented: $editNote) {
            NoteEditor(text: note) { text in
                update { try await model.user.setNote(text, for: id) }
            }
        }
    }

    private func content(_ detail: EntryDetail) -> some View {
        List {
            if detail.entry.kind != .sentence {
                entryHeader(detail)
                ReadingTable(detail: detail)
            } else if !note.isEmpty {
                Button { editNote = true } label: {
                    Label { Text(note) } icon: { Image(systemName: "note.text") }
                }
            }
            if detail.entry.kind == .sentence { exampleRows(detail) }
            if detail.entry.kind == .word && detail.entry.glyph.count == 1 && !detail.examples.isEmpty {
                Section("Examples") { exampleRows(detail) }
            }

            if detail.entry.kind == .character {
                ForEach(detail.japaneseForms) { form in
                    if form.target == id {
                        AlignedRow(label: "Japanese form", value: form.glyph, speech: "ja-JP")
                    } else {
                        NavigationLink(value: DictionaryRoute.entry(form.target)) {
                            AlignedRow(label: "Japanese form", value: form.glyph, speech: "ja-JP")
                        }
                        .accessibilityIdentifier("japaneseForm-\(form.target)")
                    }
                }
                Section {
                    if let component = detail.phoneticComponent {
                        NavigationLink(value: DictionaryRoute.phonetics(component)) {
                            LabeledContent("Phonetic", value: component)
                        }
                        .accessibilityIdentifier("phoneticGroup")
                    }
                    if !detail.history.isEmpty || !detail.readings.isEmpty {
                        NavigationLink(value: DictionaryRoute.sound(id)) {
                            Label("Sound", systemImage: "waveform")
                        }
                    }
                    if detail.strokes != nil || !detail.variants.isEmpty || !detail.radicals.isEmpty {
                        NavigationLink(value: DictionaryRoute.form(id)) {
                            Label("Form", systemImage: "square.on.square")
                        }
                    }
                }
            }
            if !wordCharacters.isEmpty {
                Section("Characters") {
                    ForEach(wordCharacters) { character in
                        if let entry = character.entry {
                            NavigationLink(value: DictionaryRoute.entry(entry.id)) { ResultRow(entry: entry) }
                                .accessibilityIdentifier("wordCharacter-\(character.id)")
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: character.glyph).font(.title3.weight(.semibold))
                                Text("Entry unavailable").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if !words.isEmpty {
                Section("Words") {
                    ForEach(words) { entry in
                        CompoundLink(entry: entry)
                    }
                    NavigationLink("More Words", value: DictionaryRoute.words(id))
                }
            }
            if detail.entry.kind == .word && detail.entry.glyph.count > 1 && !detail.examples.isEmpty {
                Section("Examples") { exampleRows(detail) }
            }
            NavigationLink(value: DictionaryRoute.sources(ids: detail.sources.map(\.id), entry: id)) {
                Label("Sources", systemImage: "book.closed")
            }
        }
        .dictionaryList()
    }

    @ViewBuilder
    private func exampleRows(_ detail: EntryDetail) -> some View {
        ForEach(Array(detail.examples.enumerated()), id: \.element.id) { index, example in
            ExampleSentence(example: example, number: index, model: model) {
                exampleCharacter = $0
            } add: {
                savingExample = example
            }
        }
    }

    @ViewBuilder
    private func entryHeader(_ detail: EntryDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 13) { heading(detail) }
                VStack(alignment: .leading, spacing: 4) { heading(detail) }
            }
            let alternatives = detail.forms.filter { !$0.glyph.utf8.elementsEqual(detail.entry.glyph.utf8) }.map(\.glyph)
            if !alternatives.isEmpty {
                Text(alternatives.joined(separator: " · ")).font(.title3).foregroundStyle(.secondary)
            }
            ForEach(Array(detail.gloss.split(separator: "\n").enumerated()), id: \.offset) { _, sense in
                Text(sense).font(.body)
            }
            if !note.isEmpty {
                Button { editNote = true } label: {
                    Label { Text(note).lineLimit(2) } icon: { Image(systemName: "note.text") }
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
        Button { addToList = true } label: {
            Label("Add to List", systemImage: "text.badge.plus")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("addEntryToList")
    }

    @ViewBuilder
    private func heading(_ detail: EntryDetail) -> some View {
        Text(detail.entry.glyph)
            .font(.system(size: glyphSize, weight: .medium))
        if known { Text("Known JP").font(.footnote).foregroundStyle(.secondary) }
        if !detail.readings(for: .mandarin).isEmpty, model.mandarinSpeech.isAvailable {
            Button {
                do {
                    let syllables = detail.mandarin.split(separator: " ").map(String.init)
                    try model.mandarinSpeech.speak(detail.entry.glyph, syllables: syllables)
                }
                catch { model.report(error) }
            } label: {
                Label("Synthesized", systemImage: "speaker.wave.2")
                    .font(.footnote)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play synthesized Mandarin")
            .accessibilityHint("iOS chooses the reading")
            .accessibilityIdentifier("playMandarin")
        }
    }

    private func update(_ operation: @escaping () async throws -> Void) {
        Task {
            do {
                try await operation()
                model.changed()
            } catch { model.report(error) }
        }
    }

    private func refreshUser() async {
        do {
            memberships = try await model.user.memberships(for: id)
            known = try await model.user.knowsJapanese(id)
            note = try await model.user.note(for: id)
        } catch { model.report(error) }
    }
}

private struct ExampleSentence: View {
    let example: SentenceExample
    let number: Int
    let model: AppModel
    let open: (String) -> Void
    let add: () -> Void
    @ScaledMetric(relativeTo: .title2) private var size = 26.0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        VStack(alignment: .leading, spacing: 4) {
            layout {
                SentenceLayout {
                    ForEach(example.units) { unit in
                        if let id = unit.characterID {
                            Button { open(id) } label: {
                                column(unit)
                                    .foregroundStyle(unit.highlighted ? Theme.accent : Color.primary)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: unit.glyph + ", " + unit.pinyin))
                            .accessibilityIdentifier("example-\(number)-\(unit.id)")
                        } else {
                            column(unit)
                                .foregroundStyle(.secondary)
                                .layoutValue(key: SentencePunctuation.self, value: true)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 0) {
                    SentenceAudio(speech: model.mandarinSpeech, example: example, number: number, report: model.report)
                    Button(action: add) {
                        Label("Add to List", systemImage: "text.badge.plus")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("addExample-\(number)")
                }
                .buttonStyle(.borderless)
                .fixedSize()
            }
            Text(verbatim: example.translation)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("translation-\(number)")
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
    }

    private func column(_ unit: SentenceExample.Unit) -> some View {
        PinyinColumn(glyph: unit.glyph, syllable: unit.pinyin, size: size,
                     width: unit.characterID == nil ? size * 0.6 : size,
                     tint: unit.highlighted ? Theme.accent : Color.primary.opacity(0.78))
            .frame(minHeight: 44)
    }
}

private struct PinyinColumn: View {
    let glyph: String
    let syllable: String
    let size: CGFloat
    let width: CGFloat
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: syllable)
                .font(.system(size: size * 0.45, weight: .medium))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .frame(width: width * 0.93, height: size * 0.6)
            Text(verbatim: glyph)
                .font(.system(size: size))
                .fixedSize()
                .frame(width: width, alignment: syllable.isEmpty ? .leading : .center)
        }
    }
}

private struct SentenceAudio: View {
    @ObservedObject var speech: MandarinSpeech
    let example: SentenceExample
    let number: Int
    let report: (Error) -> Void

    var body: some View {
        if speech.isAvailable {
            let playing = speech.sentenceID == example.id
            Button {
                do {
                    let syllables = example.units.filter { $0.characterID != nil }.map(\.pinyin)
                    try speech.speak(example.text, syllables: syllables, sentenceID: example.id)
                }
                catch { report(error) }
            } label: {
                Image(systemName: playing ? "stop.fill" : "speaker.wave.2")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(playing ? "Stop" : "Play synthesized Mandarin")
            .accessibilityIdentifier("playExample-\(number)")
        }
    }
}

private struct SentencePunctuation: LayoutValueKey {
    static let defaultValue = false
}

/// Keep a closing mark with its preceding character when a sentence wraps.
private struct SentenceLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = layout(width: bounds.width, subviews: subviews).positions
        for (view, position) in zip(subviews, positions) {
            view.place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                       anchor: .leading, proposal: .unspecified)
        }
    }

    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = sizes.map(\.height).max() ?? 0
        var positions: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, longest: CGFloat = 0
        for index in subviews.indices {
            let next = index + 1
            let trailing = next < sizes.count && subviews[next][SentencePunctuation.self] ? sizes[next].width : 0
            if x > 0, x + sizes[index].width + trailing > width, !subviews[index][SentencePunctuation.self] {
                y += height
                x = 0
            }
            positions.append(CGPoint(x: x, y: y + height / 2))
            x += sizes[index].width
            longest = max(longest, x)
        }
        return (CGSize(width: longest, height: y + height), positions)
    }
}

struct ReadingTable: View {
    let detail: EntryDetail

    private var systems: [ReadingSystem] {
        [.mandarin, .cantonese, detail.readings(for: .on).isEmpty ? .onRomaji : .on,
         .vietnamese, .korean]
    }

    var body: some View {
        ForEach(systems, id: \.self) { system in
            let value = system == .mandarin ? detail.mandarin
                : detail.readings(for: system).map(\.value).joined(separator: " · ")
            if !value.isEmpty {
                AlignedRow(label: system.label, value: value, speech: system.voiceLanguage)
            }
        }
    }
}

struct AlignedRow: View {
    let label: LocalizedStringKey
    let value: String
    var speech: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 9))
        layout {
            Text(label)
                .foregroundStyle(.secondary)
                .font(.subheadline)
                .frame(width: typeSize.isAccessibilitySize ? nil : 117, alignment: .leading)
            if let speech {
                SpokenReading(value: value, language: speech)
            } else {
                Text(value).font(.body).textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct SpokenReading: UIViewRepresentable {
    let value: String
    let language: String

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.text = value
        label.font = .preferredFont(forTextStyle: .body)
        label.accessibilityLanguage = language
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}

private struct CompoundLink: View {
    let entry: EntrySummary
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 25

    var body: some View {
        let hanzi = Array(entry.glyph.unicodeScalars)
        let syllables = entry.preview.split(separator: " ")
        let meaning = entry.gloss.replacingOccurrences(of: "\n", with: " · ")
        NavigationLink(value: DictionaryRoute.entry(entry.id)) {
            VStack(alignment: .leading, spacing: 4) {
                if entry.isHanziWord && hanzi.count == syllables.count {
                    SentenceLayout {
                        ForEach(hanzi.indices, id: \.self) { i in
                            PinyinColumn(glyph: String(hanzi[i]), syllable: String(syllables[i]),
                                         size: size, width: size * 1.1, tint: Theme.accent)
                        }
                    }
                } else {
                    // Mixed scripts and non-aligned readings stay together as a headword.
                    if !entry.preview.isEmpty {
                        Text(entry.preview).font(.subheadline).foregroundStyle(Theme.accent)
                    }
                    Text(entry.glyph).font(.title2)
                }
                if !meaning.isEmpty {
                    Text(meaning).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [entry.glyph, entry.preview, meaning]
                .filter { !$0.isEmpty }.joined(separator: ", ")))
        }
    }
}

struct CompoundScreen: View {
    let model: AppModel
    let id: String
    @State private var entries: [EntrySummary] = []

    var body: some View {
        List(entries) { entry in CompoundLink(entry: entry) }
            .dictionaryList()
            .navigationTitle("Words")
            .task {
                do { entries = try await model.dictionary.compounds(for: id, limit: 100) }
                catch { model.report(error) }
            }
    }
}

struct FormScreen: View {
    let detail: EntryDetail

    var body: some View {
        List {
            if let strokes = detail.strokes { AlignedRow(label: "Strokes", value: String(strokes)) }
            if !detail.radicals.isEmpty { AlignedRow(label: "Radical index", value: detail.radicals) }
            AlignedRow(label: "Unicode", value: detail.entry.id)
            if !detail.variants.isEmpty {
                Section("Variants") {
                    ForEach(detail.variants) { variant in
                        NavigationLink(value: DictionaryRoute.entry(variant.target)) {
                            AlignedRow(label: label(variant.property), value: variant.glyph)
                        }
                        .accessibilityIdentifier("variant-\(variant.id)")
                    }
                }
            }
        }
        .dictionaryList()
        .navigationTitle("Form")
    }

    private func label(_ property: String) -> LocalizedStringKey {
        switch property {
        case "kSimplifiedVariant": "Simplified"
        case "kTraditionalVariant": "Traditional"
        case "compatibilityInverse": "Compatibility"
        case "kCompatibilityVariant": "Unified"
        case "kZVariant": "Z variant"
        case "kJapaneseNewVariant": "Shinjitai"
        case "kJapaneseOldVariant": "Kyūjitai"
        default: "Variant"
        }
    }
}

struct SourceScreen: View {
    let sources: [Source]
    var detail: EntryDetail?

    var body: some View {
        List {
            ForEach(sources) { source in
                Section {
                    if let url = source.url { Link(source.title, destination: url) }
                    else { Text(source.title) }
                    if let licenseURL = licenseURL(for: source) {
                        Link("\(source.version) · \(source.license)", destination: licenseURL).font(.subheadline)
                    } else {
                        Text(verbatim: "\(source.version) · \(source.license)").font(.subheadline)
                    }
                    Text(source.credit).font(.footnote).foregroundStyle(.secondary)
                    if let detail {
                        let variants = detail.variants + detail.japaneseForms
                        let properties = Set(detail.readings.filter { $0.source == source.id }.map(\.property)
                                             + variants.filter { $0.source == source.id }.map(\.property))
                        if !properties.isEmpty {
                            Text(properties.sorted().joined(separator: " · ")).font(.footnote).textSelection(.enabled)
                        }
                    }
                    if source.id == "tatoeba", let detail {
                        ForEach(detail.examples.filter { !$0.credits.isEmpty }) { example in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(example.text).font(.subheadline)
                                ForEach(example.credits) { credit in
                                    if let url = URL(string: "https://tatoeba.org/en/sentences/show/\(credit.id)") {
                                        Link("\(credit.author) · #\(String(credit.id))", destination: url)
                                            .font(.footnote).buttonStyle(.borderless)
                                    }
                                }
                            }
                        }
                    }
                    if source.id == "mmh", let url = DictionaryResources.url("MakeMeAHanzi-License", extension: "txt"),
                       let license = try? String(contentsOf: url, encoding: .utf8) {
                        DisclosureGroup("License") { Text(license).font(.footnote).textSelection(.enabled) }
                    }
                }
            }
            if detail == nil {
                if let url = DictionaryResources.url("Unicode-License", extension: "txt"),
                   let license = try? String(contentsOf: url, encoding: .utf8) {
                    DisclosureGroup("Unicode License") { Text(license).font(.footnote).textSelection(.enabled) }
                }
                if let url = DictionaryResources.url("FSRS-License", extension: "txt"),
                   let license = try? String(contentsOf: url, encoding: .utf8) {
                    DisclosureGroup("FSRS License") { Text(license).font(.footnote).textSelection(.enabled) }
                }
            }
        }
        .dictionaryList()
        .navigationTitle("Sources")
    }

    private func licenseURL(for source: Source) -> URL? {
        switch source.license {
        case "CC BY-SA 4.0": URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")
        case "CC BY 2.0 FR": URL(string: "https://creativecommons.org/licenses/by/2.0/fr/")
        case "CC BY 4.0": URL(string: "https://creativecommons.org/licenses/by/4.0/")
        case "Unicode License v3": URL(string: "https://www.unicode.org/license.txt")
        default: nil
        }
    }
}
