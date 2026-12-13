import Foundation

public struct SoundAssessment: Sendable {
    public let patterns: [SoundPattern]
    public let comparisons: [CodaAssessment]
    public let history: [HistoricalRecord]
    public let historicalVariant: Variant?
    public let sources: [Source]
}

public struct CodaAssessment: Identifiable, Sendable {
    public enum Outcome: Sendable {
        case documented
        case proposed(CodaMatch)
        case missingReading
        case missingHistory
        case ambiguous
        case outsideRules
    }

    public var id: ReadingSystem { system }
    public let system: ReadingSystem
    public let outcome: Outcome
}

public struct CodaMatch: Sendable {
    public let historicalCoda: String
    public let modernEndings: String
    public let readings: [Reading]
    public let source: Source
}

enum CodaComparison {
    static let systems: [ReadingSystem] = [.korean, .vietnamese, .on]

    private static let codas = ["ng", "m", "n", "p", "t", "k", "j", "w"]
    private static let open = "∅"
    private static let koreanFinals: [UInt32: String] = [
        0: open, 1: "ㄱ", 4: "ㄴ", 8: "ㄹ", 16: "ㅁ", 17: "ㅂ", 21: "ㅇ"
    ]
    private static let japaneseFinals = [
        "ku": "ク", "ki": "キ", "chi": "チ", "ti": "チ", "tsu": "ツ", "tu": "ツ", "n": "ン"
    ]

    private static let rules: [ReadingSystem: [String: Set<String>]] = [
        .korean: [
            "m": ["ㅁ"], "n": ["ㄴ"], "ng": ["ㅇ"], "p": ["ㅂ"], "t": ["ㄹ"], "k": ["ㄱ"],
            "j": [open], "w": [open], open: [open]
        ],
        .vietnamese: [
            "m": ["m"], "n": ["n"], "ng": ["ng", "nh"], "p": ["p"], "t": ["t"], "k": ["c", "ch"]
        ],
        .on: ["n": ["ン"], "t": ["チ", "ツ"], "k": ["キ", "ク"]]
    ]

    private static let ruleSources: [ReadingSystem: String] = [
        .korean: "ito-2014", .vietnamese: "kirby-alves", .on: "heffernan"
    ]

    static func outcome(
        for system: ReadingSystem, detail: EntryDetail, history: [HistoricalRecord], catalog: [Source]
    ) -> CodaAssessment.Outcome {
        let readings = detail.readings(for: system) + (system == .on ? detail.readings(for: .onRomaji) : [])
        guard !readings.isEmpty else { return .missingReading }
        guard !history.isEmpty else { return .missingHistory }
        let historicalCodas = Set(history.map { historicalCoda($0.value) })
        guard historicalCodas.count == 1 else { return .ambiguous }
        guard let coda = historicalCodas.first ?? nil, let expected = rules[system]?[coda],
              let source = catalog.first(where: { $0.id == ruleSources[system] }) else {
            return .outsideRules
        }
        let endings = Set(readings.map(modernEnding))
        let matching = Set(endings.compactMap { $0 }).intersection(expected)
        guard !matching.isEmpty else { return .outsideRules }
        guard matching.count == endings.count else { return .ambiguous }
        return .proposed(CodaMatch(historicalCoda: notation(coda),
                                   modernEndings: matching.sorted().map(notation).joined(separator: " / "),
                                   readings: readings, source: source))
    }

    private static func notation(_ ending: String) -> String {
        ending == open ? ending : "−\(ending)"
    }

    private static func historicalCoda(_ value: String) -> String? {
        // Baxter notation marks rising and departing tone with X and H.
        let syllable = value.last == "X" || value.last == "H" ? value.dropLast() : value[...]
        if let ending = codas.first(where: { syllable.hasSuffix($0) }) { return ending }
        guard let last = syllable.last, "aeiou".contains(last) else { return nil }
        return open
    }

    private static func modernEnding(_ reading: Reading) -> String? {
        switch reading.system {
        case .korean:
            let scalars = reading.value.precomposedStringWithCanonicalMapping.unicodeScalars
            guard scalars.count == 1, let code = scalars.first?.value, (0xAC00...0xD7A3).contains(code) else { return nil }
            return koreanFinals[(code - 0xAC00) % 28]
        case .vietnamese:
            return ["ng", "nh", "ch", "m", "n", "p", "t", "c"].first { reading.value.hasSuffix($0) }
        case .on:
            return reading.value.last.map(String.init)
        case .onRomaji:
            let romaji = reading.value.lowercased()
            return japaneseFinals.first { romaji.hasSuffix($0.key) }?.value
        default:
            return nil
        }
    }
}
