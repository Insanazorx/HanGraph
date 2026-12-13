import HanGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsScreen: View {
    let model: AppModel
    @Environment(DailyWordNotifications.self) private var notifications
    @AppStorage("dailyWordEnabled") private var dailyWordEnabled = true
    @State private var document: JSONDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: Data?

    var body: some View {
        List {
            Toggle(isOn: $dailyWordEnabled) {
                HStack {
                    Label("Daily Word", systemImage: "bell")
                    Spacer()
                    if dailyWordEnabled && notifications.scheduled {
                        Text("09:00").monospacedDigit().foregroundStyle(.secondary)
                            .accessibilityIdentifier("dailyWordTime")
                    }
                }
            }
            .accessibilityIdentifier("dailyWordToggle")
            if dailyWordEnabled && notifications.denied,
               let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                Link("Allow Notifications", destination: url)
            }
            NavigationLink(value: DictionaryRoute.sources()) { Label("Sources", systemImage: "book.closed") }
            Button("Export Progress", systemImage: "square.and.arrow.up") {
                Task {
                    do {
                        document = JSONDocument(data: try await model.user.exportProgress())
                        exporting = true
                    } catch { model.report(error) }
                }
            }
            Button("Import Progress", systemImage: "square.and.arrow.down") { importing = true }
        }
        .dictionaryList()
        .navigationTitle("Settings")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "HanGraph Progress") { result in
            if case .failure(let error) = result { model.report(error) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                pending = try JSONDocument(url: result.get()).data
            } catch { model.report(error) }
        }
        .confirmationDialog("Replace existing progress?", isPresented: Binding(
            get: { pending != nil },
            set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible) {
            Button("Replace", role: .destructive) {
                guard let data = pending else { return }
                Task {
                    do {
                        try await model.user.importProgress(data)
                        model.changed()
                    } catch { model.report(error) }
                }
            }
        }
    }
}

struct JSONDocument: FileDocument {
    static nonisolated let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        data = try Data(contentsOf: url)
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
