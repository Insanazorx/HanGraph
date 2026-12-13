import HanGraphCore
import SwiftUI

@main
struct HanGraphApp: App {
    @State private var model: AppModel?
    @State private var startupIssue: String?
    @State private var notifications = DailyWordNotifications()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("dailyWordEnabled") private var dailyWordEnabled = true

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    MainTabs(model: model)
                        .environment(notifications)
                        .task {
                            do {
                                if try await model.user.installParticleList(dictionary: model.dictionary) {
                                    print("HanGraph installed the bundled grammar list.")
                                    model.changed()
                                }
                            } catch { model.report(error) }
                        }
                        .onChange(of: scenePhase, initial: true) { _, phase in
                            guard phase == .active else { return }
                            #if DEBUG
                            if ProcessInfo.processInfo.environment["HANGRAPH_UI_TEST_ID"] != nil { return }
                            #endif
                            notifications.refresh(enabled: dailyWordEnabled, model: model)
                        }
                        .onChange(of: dailyWordEnabled) { _, enabled in
                            notifications.refresh(enabled: enabled, model: model)
                        }
                        .sheet(item: $notifications.destination) { destination in
                            NavigationStack {
                                EntryScreen(id: destination.id, model: model)
                                    .dictionaryDestinations(model)
                                    .toolbar {
                                        ToolbarItem(placement: .cancellationAction) {
                                            Button("Close", systemImage: "xmark") { notifications.destination = nil }
                                        }
                                    }
                            }
                        }
                } else if let startupIssue {
                    ContentUnavailableView {
                        Label("Storage", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(startupIssue)
                    } actions: {
                        Button("Retry", action: open)
                    }
                } else {
                    ProgressView().task { open() }
                }
            }
            .tint(Theme.accent)
        }
    }

    private func open() {
        startupIssue = nil
        do {
            let user: UserStore
            #if DEBUG
            if let raw = ProcessInfo.processInfo.environment["HANGRAPH_UI_TEST_ID"],
               let id = UUID(uuidString: raw) {
                let file = FileManager.default.temporaryDirectory
                    .appendingPathComponent("UITests/\(id.uuidString)/Progress.sqlite")
                user = try UserStore(url: file)
            } else {
                user = try UserStore.openDefault()
            }
            #else
            user = try UserStore.openDefault()
            #endif
            model = try AppModel(dictionary: SQLiteDictionary(), user: user)
        } catch {
            startupIssue = error.localizedDescription
        }
    }
}

@MainActor @Observable
final class AppModel {
    let dictionary: SQLiteDictionary
    let user: UserStore
    let mandarinSpeech = MandarinSpeech()
    var revision = 0
    var issue: String?

    init(dictionary: SQLiteDictionary, user: UserStore) {
        self.dictionary = dictionary
        self.user = user
    }

    func report(_ error: Error) {
        if !(error is CancellationError) { issue = error.localizedDescription }
    }

    func changed() { revision += 1 }
}

struct MainTabs: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView {
            NavigationStack {
                SearchScreen(model: model).dictionaryDestinations(model)
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
            NavigationStack {
                CharacterIndex(model: model).dictionaryDestinations(model)
            }
            .tabItem { Label("Chars", systemImage: "square.grid.3x3") }
            NavigationStack {
                PinyinScreen(model: model).dictionaryDestinations(model)
            }
            .tabItem { Label("Pinyin Chart", systemImage: "textformat.abc") }
            NavigationStack {
                ListsScreen(model: model).dictionaryDestinations(model)
            }
            .tabItem { Label("Lists", systemImage: "list.bullet.rectangle") }
            NavigationStack {
                StudyScreen(model: model).dictionaryDestinations(model)
            }
            .tabItem { Label("Study", systemImage: "rectangle.on.rectangle") }
        }
        .alert("HanGraph", isPresented: Binding(
            get: { model.issue != nil },
            set: { if !$0 { model.issue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.issue ?? "")
        }
    }
}

enum DictionaryRoute: Hashable {
    case entry(String)
    case characters(CharacterGrid.Repertoire)
    case phonetics(String?)
    case list(ListDetail.Kind)
    case sound(String)
    case form(String)
    case words(String)
    case evidence(entry: String, pattern: String)
    case proposed(entry: String, system: ReadingSystem)
    case sources(ids: [String]? = nil, entry: String? = nil)
    case settings

    @MainActor @ViewBuilder
    func destination(_ model: AppModel) -> some View {
        switch self {
        case .entry(let id):
            EntryScreen(id: id, model: model)
        case .characters(let repertoire):
            CharacterGrid(model: model, repertoire: repertoire)
        case .phonetics(let component):
            PhoneticComponentsScreen(model: model, component: component)
        case .list(let kind):
            ListDetail(model: model, kind: kind)
        case .sound(let id):
            DictionaryPage(model: model) { try await model.dictionary.detail(id) } content: { detail in
                SoundScreen(detail: detail, model: model)
            }
        case .form(let id):
            DictionaryPage(model: model) { try await model.dictionary.detail(id) } content: { detail in
                FormScreen(detail: detail)
            }
        case .words(let id):
            CompoundScreen(model: model, id: id)
        case .evidence(let entry, let pattern):
            DictionaryPage(model: model) {
                try await model.dictionary.soundPatterns(for: entry).first { $0.id == pattern }
            } content: { value in
                EvidenceScreen(pattern: value)
            }
        case .proposed(let entry, let system):
            DictionaryPage(model: model) { () async throws -> SoundAssessment? in
                guard let detail = try await model.dictionary.detail(entry) else { return nil }
                return try await model.dictionary.soundAssessment(for: detail)
            } content: { assessment in
                if let comparison = assessment.comparisons.first(where: { $0.system == system }),
                   case .proposed(let match) = comparison.outcome {
                    ProposedEvidenceScreen(system: system, match: match, assessment: assessment)
                } else {
                    EmptyState(title: "Entry unavailable", icon: "waveform")
                }
            }
        case .sources(let ids, let entry):
            DictionaryPage(model: model) {
                let catalog = try await model.dictionary.sources()
                let sources = ids?.compactMap { id in catalog.first { $0.id == id } } ?? catalog
                let detail = if let entry { try await model.dictionary.detail(entry) } else { nil as EntryDetail? }
                return (sources, detail)
            } content: { result in
                SourceScreen(sources: result.0, detail: result.1)
            }
        case .settings:
            SettingsScreen(model: model)
        }
    }
}

extension View {
    func dictionaryDestinations(_ model: AppModel) -> some View {
        navigationDestination(for: DictionaryRoute.self) { route in
            route.destination(model)
        }
    }
}

private struct DictionaryPage<Value, Content: View>: View {
    let model: AppModel
    let load: @MainActor () async throws -> Value?
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var loaded = false

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if loaded {
                EmptyState(title: "Entry unavailable", icon: "character.book.closed")
            } else {
                ProgressView()
            }
        }
        .task {
            guard !loaded else { return }
            do {
                let result = try await load()
                try Task.checkCancellation()
                value = result
                loaded = true
            } catch is CancellationError {
                return
            } catch {
                loaded = true
                model.report(error)
            }
        }
    }
}
