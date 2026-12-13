import HanGraphCore
import SwiftUI

struct SoundScreen: View {
    let detail: EntryDetail
    let model: AppModel
    @State private var assessment: SoundAssessment?

    var body: some View {
        List {
            Section { ReadingTable(detail: detail) }
            let historical = assessment?.history ?? detail.history.filter { $0.system == "baxter" }
            if !historical.isEmpty {
                Section {
                    ReconstructionRows(history: historical, variant: assessment?.historicalVariant)
                } header: {
                    Text("Middle Chinese")
                } footer: {
                    Text("Reconstructed · Baxter · PHONO-ML")
                }
            }
            if let assessment, !assessment.patterns.isEmpty || !assessment.comparisons.isEmpty {
                Section("Correspondences") {
                    ForEach(assessment.patterns) { pattern in
                        NavigationLink(value: DictionaryRoute.evidence(entry: detail.entry.id, pattern: pattern.id)) {
                            AlignedRow(label: pattern.system.label,
                                       value: "\(pattern.historicalCoda) → \(pattern.modernCoda)")
                        }
                        .accessibilityIdentifier("soundPattern-\(pattern.id)")
                    }
                    ForEach(assessment.comparisons) { comparison in
                        comparisonRow(comparison)
                    }
                }
            }
            let fanqie = detail.history.filter { $0.system == "fanqie" }
            let sbgy = detail.history.filter { $0.system == "sbgy" }
            if !fanqie.isEmpty || !sbgy.isEmpty {
                Section("Historical Records") {
                    if !fanqie.isEmpty {
                        AlignedRow(label: "Fǎnqiè", value: fanqie.map(\.value).joined(separator: " · "), speech: "zh-CN")
                    }
                    if !sbgy.isEmpty {
                        AlignedRow(label: "Guǎngyùn index", value: sbgy.map(\.value).joined(separator: " · "))
                    }
                }
            }
            if !historical.isEmpty || !detail.history.isEmpty {
                let sources = assessment?.sources ?? detail.sources
                NavigationLink(value: DictionaryRoute.sources(ids: sources.map(\.id), entry: detail.entry.id)) {
                    Label("Sources", systemImage: "book.closed")
                }
            }
        }
        .dictionaryList()
        .navigationTitle("Sound")
        .task {
            do { assessment = try await model.dictionary.soundAssessment(for: detail) }
            catch { model.report(error) }
        }
    }

    @ViewBuilder
    private func comparisonRow(_ comparison: CodaAssessment) -> some View {
        switch comparison.outcome {
        case .documented:
            EmptyView()
        case .proposed(let match):
            NavigationLink(value: DictionaryRoute.proposed(entry: detail.entry.id, system: comparison.system)) {
                VStack(alignment: .leading, spacing: 4) {
                    AlignedRow(label: comparison.system.label, value: "\(match.historicalCoda) · \(match.modernEndings)")
                    Text("Proposed").font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("proposedCoda-\(comparison.system.rawValue)")
        case .missingReading:
            statusRow(comparison.system, status: "Reading unavailable")
        case .missingHistory:
            statusRow(comparison.system, status: "Historical record unavailable")
        case .ambiguous:
            statusRow(comparison.system, status: "Multiple possible pairings")
        case .outsideRules:
            statusRow(comparison.system, status: "No match with current rules")
        }
    }

    private func statusRow(_ system: ReadingSystem, status: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(system.label).font(.subheadline)
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ReconstructionRows: View {
    let history: [HistoricalRecord]
    let variant: Variant?

    var body: some View {
        if let variant {
            AlignedRow(label: "Older Japanese form", value: variant.glyph, speech: "ja-JP")
        }
        ForEach(history) { value in
            VStack(alignment: .leading, spacing: 4) {
                Text(value.value).font(.body.monospaced())
                Text(value.reference).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }
}

struct ProposedEvidenceScreen: View {
    let system: ReadingSystem
    let match: CodaMatch
    let assessment: SoundAssessment

    var body: some View {
        List {
            Section {
                AlignedRow(label: "Middle Chinese", value: match.historicalCoda)
                AlignedRow(label: system.label, value: match.modernEndings)
            } footer: {
                Text("The endings agree with a published pattern. The original reading for this borrowing remains uncertain.")
            }
            Section("Reconstructed · Baxter · PHONO-ML") {
                ReconstructionRows(history: assessment.history, variant: assessment.historicalVariant)
            }
            Section {
                ForEach(match.readings) { reading in
                    AlignedRow(label: LocalizedStringKey(reading.property), value: reading.value,
                               speech: reading.system == .onRomaji ? nil : reading.system.voiceLanguage)
                }
            } header: {
                Text(system.label)
            }
            let ids = Set(assessment.history.map(\.source) + match.readings.map(\.source)
                          + [assessment.historicalVariant?.source].compactMap { $0 })
            let sources = [match.source.id] + assessment.sources.map(\.id).filter { ids.contains($0) }
            NavigationLink(value: DictionaryRoute.sources(ids: sources)) { Label("Sources", systemImage: "book.closed") }
        }
        .dictionaryList()
        .navigationTitle("Proposed")
    }
}

struct EvidenceScreen: View {
    let pattern: SoundPattern

    var body: some View {
        List {
            AlignedRow(label: "Middle Chinese", value: pattern.historicalCoda)
            AlignedRow(label: pattern.system.label, value: pattern.modernCoda)
            Section("Examples") {
                ForEach(pattern.examples) { example in
                    NavigationLink(value: DictionaryRoute.entry(example.id)) {
                        AlignedRow(label: LocalizedStringKey(example.glyph), value: "\(example.historical) → \(example.modern)")
                    }
                    .accessibilityIdentifier("soundExample-\(example.id)")
                }
            }
            if !pattern.contrasts.isEmpty {
                Section("Different Coda") {
                    ForEach(pattern.contrasts) { example in
                        NavigationLink(value: DictionaryRoute.entry(example.id)) {
                            AlignedRow(label: LocalizedStringKey(example.glyph), value: "\(example.historical) → \(example.modern)")
                        }
                        .accessibilityIdentifier("soundExample-\(example.id)")
                    }
                }
            }
            NavigationLink(value: DictionaryRoute.sources(ids: pattern.sources.map(\.id))) {
                Label("Sources", systemImage: "book.closed")
            }
        }
        .dictionaryList()
        .navigationTitle("Evidence")
    }
}
