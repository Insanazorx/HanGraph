import HanGraphCore
import SwiftUI

struct ListsScreen: View {
    let model: AppModel
    @State private var lists: [SavedList] = []
    @State private var noteCount = 0
    @State private var knownCount = 0
    @State private var joyoMandarinCount: Int?
    @State private var create = false
    @State private var name = ""
    @State private var listToDelete: SavedList?
    @State private var importing = false

    var body: some View {
        List {
            NavigationLink(value: DictionaryRoute.list(.history)) {
                ListMenuRow(title: Text("History"), icon: "clock")
            }
            NavigationLink(value: DictionaryRoute.list(.notes)) {
                ListMenuRow(title: Text("Notes"), icon: "note.text", count: noteCount)
            }
            if knownCount > 0 {
                NavigationLink(value: DictionaryRoute.list(.knownJapanese)) {
                    ListMenuRow(title: Text("Known JP"), icon: "checkmark.circle", count: knownCount)
                }
            }
            if let joyoMandarinCount {
                let kind = ListDetail.Kind.joyoMandarin
                NavigationLink(value: DictionaryRoute.list(kind)) {
                    ListMenuRow(title: kind.title, icon: "character.book.closed", count: joyoMandarinCount)
                }
                .accessibilityIdentifier("joyoMandarinList")
            }
            ForEach(lists) { list in
                NavigationLink(value: DictionaryRoute.list(.saved(list))) {
                    ListMenuRow(title: list.title, icon: list.icon, count: list.count)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if list.id != SavedList.favorites {
                        Button("Delete", systemImage: "trash", role: .destructive) { listToDelete = list }
                    }
                }
            }
        }
        .dictionaryList()
        .navigationTitle("Lists")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink(value: DictionaryRoute.settings) { Label("Settings", systemImage: "gearshape") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { name = ""; create = true } label: { Label("New List", systemImage: "plus") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Import List", systemImage: "square.and.arrow.down") { importing = true }
                } label: { Label("List actions", systemImage: "ellipsis.circle") }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let data = try JSONDocument(url: result.get()).data
                Task {
                    do {
                        try await model.user.importList(data, dictionary: model.dictionary)
                        model.changed()
                    } catch { model.report(error) }
                }
            } catch { model.report(error) }
        }
        .alert("New List", isPresented: $create) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let proposed = name
                Task {
                    do {
                        _ = try await model.user.createList(proposed)
                        model.changed()
                    } catch { model.report(error) }
                }
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Delete List", isPresented: Binding(
            get: { listToDelete != nil }, set: { if !$0 { listToDelete = nil } }
        ), titleVisibility: .visible, presenting: listToDelete) { list in
            Button("Delete List", role: .destructive) {
                Task {
                    do {
                        try await model.user.deleteList(list.id)
                        model.changed()
                    } catch { model.report(error) }
                }
            }
        }
        .task(id: model.revision) {
            do {
                lists = try await model.user.lists()
                noteCount = try await model.user.notes().count
                knownCount = try await model.user.knownJapanese().count
            } catch { model.report(error) }
        }
        .task {
            do { joyoMandarinCount = try await model.dictionary.joyoMandarinCount() }
            catch { model.report(error) }
        }
    }
}

extension SavedList {
    var title: Text { id == Self.favorites ? Text("Favorites") : Text(name) }
    var icon: String { id == Self.favorites ? "bookmark" : "list.bullet.rectangle" }
}

struct ListMenuRow: View {
    let title: Text
    let icon: String
    var count: Int?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Theme.accent)
                .frame(width: 26).accessibilityHidden(true)
            (title + (count.map { Text(" (\($0))").foregroundColor(.secondary) } ?? Text("")))
                .foregroundStyle(.primary)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

struct ListDetail: View {
    enum Kind: Hashable {
        case history, notes, knownJapanese, joyoMandarin, saved(SavedList)

        var title: Text {
            switch self {
            case .history: Text("History")
            case .notes: Text("Notes")
            case .knownJapanese: Text("Known JP")
            case .joyoMandarin: Text("Jōyō × Mandarin")
            case let .saved(list): list.title
            }
        }
    }

    let model: AppModel
    let kind: Kind
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [EntrySummary] = []
    @State private var notes: [String: String] = [:]
    @State private var list: SavedList?
    @State private var showRows = false
    @State private var add = false
    @State private var savingEntry = false
    @State private var review: ReviewSession.Target?
    @State private var sections: [GrammarSection] = []
    @State private var rename = false
    @State private var delete = false
    @State private var name = ""
    @State private var loaded = false
    @State private var export: (document: JSONDocument, filename: String)?
    @State private var exporting = false

    private var fullTitle: String? {
        guard case let .saved(original) = kind else { return nil }
        let title = list?.name ?? original.name
        return title.count > 26 ? title : nil
    }

    private var reviewTarget: ReviewSession.Target? {
        if let list { return .saved(list) }
        if kind == .joyoMandarin { return .joyoMandarin }
        return nil
    }

    @ViewBuilder private var entries: some View {
        if let list, list.usesCharacterGrid && !showRows {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                        if let fullTitle {
                            Text(fullTitle).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        }
                        ForEach(sections) { section in
                            Section {
                                CharacterTiles(entries: section.entries, showPinyin: true) { entry in
                                    change { try await model.user.setMembership(list.id, entry: entry.id, included: false) }
                                }
                                .padding(.vertical, 6)
                            } header: {
                                sectionHeader(section, reader: reader).id(section.id)
                            }
                        }
                    }
                }
            }
            .background(Theme.page)
        } else {
            listRows
        }
    }

    private func sectionHeader(_ section: GrammarSection, reader: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(sections) { destination in
                    Button(destination.title) { reader.scrollTo(destination.id, anchor: .top) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(section.title).fontWeight(.semibold).multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .frame(minHeight: 44)
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier("grammarGroup-" + section.id)
            Spacer(minLength: 0)
            Text(section.entries.count, format: .number).foregroundStyle(.secondary)
            Button {
                review = .grammar(section)
            } label: {
                Image(systemName: "play.fill").frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Review") + Text(" " + section.title))
            .accessibilityIdentifier("reviewGroup-" + section.id)
        }
        .font(.subheadline)
        .padding(.leading, Theme.inset)
        .padding(.trailing, 6)
        .background(Color(uiColor: .secondarySystemBackground))
    }

    private var listRows: some View {
        List {
            if let fullTitle {
                Text(fullTitle)
                    .font(.title2.weight(.semibold))
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(rows) { entry in
                NavigationLink(value: DictionaryRoute.entry(entry.id)) { ResultRow(entry: entry, note: notes[entry.id]) }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        if let list {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                change { try await model.user.setMembership(list.id, entry: entry.id, included: false) }
                            }
                        }
                    }
            }
        }
        .dictionaryList()
    }

    var body: some View {
        entries
        .overlay {
            if loaded && rows.isEmpty {
                EmptyState(title: "No entries", icon: list?.icon ?? "list.bullet").allowsHitTesting(false)
            }
        }
        .navigationTitle(fullTitle == nil ? (list?.title ?? kind.title) : Text(""))
        .toolbar {
            if reviewTarget != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { review = reviewTarget } label: { Label("Review", systemImage: "play.fill") }
                        .disabled(rows.isEmpty)
                        .accessibilityIdentifier("reviewList")
                }
            }
            if list != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { add = true } label: { Label("Add Entry", systemImage: "plus") }
                }
            }
            if list != nil || kind == .joyoMandarin {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if list?.usesCharacterGrid == true {
                            if showRows {
                                Button("Show Grid", systemImage: "square.grid.3x3") { showRows = false }
                            } else {
                                Button("Show Rows", systemImage: "list.bullet") { showRows = true }
                            }
                        }
                        Button("Export List", systemImage: "square.and.arrow.up", action: exportList)
                            .disabled(!loaded)
                        if let list, list.id != SavedList.favorites {
                            Button("Rename", systemImage: "pencil") { name = list.name; rename = true }
                            Button("Delete List", systemImage: "trash", role: .destructive) { delete = true }
                        }
                    } label: { Label("List actions", systemImage: "ellipsis.circle") }
                }
            }
        }
        .fileExporter(isPresented: $exporting, document: export?.document, contentType: .json,
                      defaultFilename: export?.filename) { result in
            export = nil
            if case .failure(let error) = result { model.report(error) }
        }
        .task(id: model.revision) { await load() }
        .sheet(isPresented: $add) {
            if let list {
                NavigationStack {
                    SearchScreen(model: model) { entry in
                        guard !savingEntry else { return }
                        savingEntry = true
                        change {
                            defer { savingEntry = false }
                            try await model.user.setMembership(list.id, entry: entry.id, included: true)
                            add = false
                        }
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { add = false } } }
                }
            }
        }
        .fullScreenCover(item: $review) { target in
            ReviewSession(model: model, target: target).tint(Theme.accent)
        }
        .alert("Rename", isPresented: $rename) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let proposed = name
                if let list { change { try await model.user.renameList(list.id, to: proposed) } }
            }
        }
        .confirmationDialog("Delete List", isPresented: $delete, titleVisibility: .visible) {
            Button("Delete List", role: .destructive) {
                if let list {
                    change {
                        try await model.user.deleteList(list.id)
                        dismiss()
                    }
                }
            }
        }
    }

    private func exportList() {
        Task {
            do {
                let archive: SavedListArchive
                if let list {
                    archive = try await model.user.listArchive(list.id)
                } else {
                    archive = SavedListArchive(name: "Jōyō × Mandarin", entries: rows.map(\.id))
                }
                let separators = CharacterSet(charactersIn: "/:").union(.controlCharacters)
                let filename = String(archive.name.prefix(80)).components(separatedBy: separators).joined(separator: " ")
                export = (JSONDocument(data: try archive.encoded()), "HanGraph - \(filename)")
                exporting = true
            } catch { model.report(error) }
        }
    }

    private func load() async {
        do {
            switch kind {
            case .history:
                let ids = try await model.user.history()
                rows = try await model.dictionary.summaries(ids)
            case .notes:
                let ids = try await model.user.notes()
                rows = try await model.dictionary.summaries(ids)
                var current = [String: String]()
                for id in ids { current[id] = try await model.user.note(for: id) }
                notes = current
            case .knownJapanese:
                let ids = try await model.user.knownJapanese()
                rows = try await model.dictionary.summaries(ids)
            case .joyoMandarin:
                rows = try await model.dictionary.joyoMandarinEntries()
            case let .saved(original):
                let currentList = try await model.user.lists().first { $0.id == original.id }
                let ids = try await model.user.entries(in: original.id)
                let currentRows = try await model.dictionary.summaries(ids)
                let groups = currentList?.usesCharacterGrid == true
                    ? try await model.dictionary.grammarSections(for: currentRows) : []
                try Task.checkCancellation()
                sections = groups
                list = currentList
                rows = currentRows
            }
            loaded = true
        } catch { model.report(error) }
    }

    private func change(_ operation: @escaping () async throws -> Void) {
        Task {
            do {
                try await operation()
                model.changed()
            } catch { model.report(error) }
        }
    }
}

struct MembershipSheet: View {
    let model: AppModel
    let entry: String
    var example: SentenceExample?
    @Environment(\.dismiss) private var dismiss
    @State private var lists: [SavedList] = []
    @State private var membership: Set<String> = []
    @State private var selected = Set<String>()
    @State private var create = false
    @State private var name = ""
    @State private var busy = false
    @State private var loadedSelection: [String] = []
    @ScaledMetric(relativeTo: .title2) private var cellSize: CGFloat = 46

    private var characters: [SentenceExample.Unit] {
        var seen = Set<String>()
        return (example?.units ?? []).filter { unit in
            guard let id = unit.characterID else { return false }
            return seen.insert(id).inserted
        }
    }

    private var entries: [String] {
        if selected.isEmpty { return [entry] }
        return characters.compactMap(\.characterID).filter(selected.contains)
    }

    var body: some View {
        NavigationStack {
            List {
                if let example {
                    Section {
                        Button {
                            selected.removeAll()
                        } label: {
                            HStack {
                                Text(example.text).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected.isEmpty ? "checkmark.circle.fill" : "circle")
                            }
                        }
                        .accessibilityIdentifier("wholeSentence")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cellSize), spacing: 4)], spacing: 4) {
                            ForEach(characters) { unit in
                                if let id = unit.characterID {
                                    let active = selected.contains(id)
                                    Button {
                                        if active { selected.remove(id) } else { selected.insert(id) }
                                    } label: {
                                        Text(unit.glyph).font(.title2)
                                            .frame(maxWidth: .infinity, minHeight: cellSize)
                                            .foregroundStyle(active ? Theme.accent : Color.primary)
                                            .background(active ? Theme.accent.opacity(0.15) : .clear,
                                                        in: .rect(cornerRadius: 6))
                                            .overlay(alignment: .topTrailing) {
                                                if active { Image(systemName: "checkmark").font(.caption2) }
                                            }
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                    .accessibilityIdentifier("select-" + id)
                                }
                            }
                        }
                    }
                    .disabled(busy)
                }
                Section {
                    Button {
                        name = ""
                        create = true
                    } label: {
                        Label("New List", systemImage: "plus")
                    }
                    ForEach(lists) { list in
                        let included = membership.contains(list.id)
                        Button {
                            save { ids in
                                try await model.user.setMembership(list.id, entries: ids, included: !included)
                            }
                        } label: {
                            HStack {
                                list.title.foregroundStyle(.primary)
                                Spacer()
                                if included { Image(systemName: "checkmark").accessibilityLabel("In List") }
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
                .disabled(busy || loadedSelection != entries)
            }
            .dictionaryList()
            .navigationTitle("Lists")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) }
            }
            .task(id: entries) { await refresh(entries) }
            .alert("New List", isPresented: $create) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    let proposed = name
                    save { ids in _ = try await model.user.createList(proposed, entries: ids) }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func refresh(_ ids: [String]) async {
        do {
            let rows = try await model.user.lists()
            let included = try await model.user.sharedMemberships(for: ids)
            guard !Task.isCancelled, entries == ids else { return }
            lists = rows
            membership = included
            loadedSelection = ids
        } catch { model.report(error) }
    }

    private func save(_ action: @escaping ([String]) async throws -> Void) {
        let ids = entries
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action(ids)
                model.changed()
                await refresh(ids)
            } catch { model.report(error) }
        }
    }
}

struct NoteEditor: View {
    @State var text: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal, 12)
                .accessibilityLabel("Note")
                .navigationTitle("Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save(text); dismiss() }
                    }
                }
        }
    }
}
