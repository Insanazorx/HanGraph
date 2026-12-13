import Foundation

public enum EntryKind: String, Sendable {
    case character, word, sentence
}

public enum SearchScope: Sendable {
    case all, characters, words

    var kind: EntryKind? {
        switch self {
        case .all: nil
        case .characters: .character
        case .words: .word
        }
    }
}

public enum ReadingSystem: String, CaseIterable, Sendable {
    case mandarin, cantonese, on, onRomaji, vietnamese, korean

    public var voiceLanguage: String {
        switch self {
        case .mandarin: "zh-CN"
        case .cantonese: "yue-Hant-HK"
        case .on, .onRomaji: "ja-JP"
        case .vietnamese: "vi-VN"
        case .korean: "ko-KR"
        }
    }
}

public struct EntrySummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: EntryKind
    public let glyph: String
    public let gloss: String
    public let preview: String
    public let isJoyo: Bool

    public var isHanziWord: Bool {
        kind == .word && !glyph.isEmpty && glyph.unicodeScalars.allSatisfy(\.properties.isIdeographic)
    }
}

public struct WordCharacter: Identifiable, Sendable {
    public let id: Int
    public let glyph: String
    public let entry: EntrySummary?
}

public struct PhoneticGroup: Identifiable, Sendable {
    public var id: String { component }
    public let component: String
    public let pinyin: String
    public let characters: [EntrySummary]

    public func matches(_ query: String) -> Bool {
        if query.isEmpty || component == query { return true }
        if let key = PinyinQuery(query) {
            return pinyin.split(separator: " ").contains { spelling in
                guard let reading = PinyinQuery(String(spelling)) else { return false }
                return key.syllable == reading.syllable && (key.tone == nil || key.tone == reading.tone)
            }
        }
        return characters.contains { $0.glyph == query }
    }
}

public struct CharacterBand: Identifiable, Hashable, Sendable {
    public let lowerRank: Int
    public let upperRank: Int
    public var id: Int { lowerRank }
    public var count: Int { upperRank - lowerRank + 1 }

    static func partition(characterCount: Int) -> [Self] {
        guard characterCount > 0 else { return [] }
        let firstLimits = [99, 249, 499, 1000].filter { $0 < characterCount }
        let subsequentLimits = stride(from: 1500, to: characterCount, by: 500)
        let upperRanks = firstLimits + Array(subsequentLimits) + [characterCount]
        return zip([0] + upperRanks, upperRanks).map { previous, current in
            Self(lowerRank: previous + 1, upperRank: current)
        }
    }
}

public struct Source: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let version: String
    public let license: String
    public let url: URL?
    public let credit: String
}

public struct Reading: Identifiable, Hashable, Sendable {
    public var id: String { "\(system.rawValue)/\(value)" }
    public let system: ReadingSystem
    public let value: String
    public let property: String
    public let source: String
}

public struct GlyphForm: Identifiable, Hashable, Sendable {
    public var id: String { "\(role)/\(glyph)" }
    public let glyph: String
    public let role: String
    public let source: String
}

public struct Variant: Identifiable, Hashable, Sendable {
    public var id: String { "\(target)/\(property)" }
    public let target: String
    public let glyph: String
    public let property: String
    public let source: String
}

public struct HistoricalRecord: Identifiable, Hashable, Sendable {
    public var id: String { "\(system)/\(value)/\(reference)" }
    public let system: String
    public let value: String
    public let reference: String
    public let source: String
}

public struct GrammarSection: Identifiable, Sendable {
    public var id: String { title }
    public let title: String
    public let entries: [EntrySummary]
}

public struct SentenceExample: Identifiable, Sendable {
    public struct Credit: Identifiable, Sendable {
        public let id: Int
        public let author: String
    }

    public struct Unit: Identifiable, Sendable {
        public let id: Int
        public let glyph: String
        public let characterID: String?
        public let pinyin: String
        public let highlighted: Bool
    }

    public let id: String
    public let text: String
    public let translation: String
    public let units: [Unit]
    public let credits: [Credit]

    init(id: String, text: String, pinyin: String, translation: String,
         target: Range<Int>, credits: [Credit]) {
        self.id = id
        self.text = text
        self.translation = translation
        self.credits = credits
        var syllables = pinyin.split(separator: " ").makeIterator()
        units = text.unicodeScalars.enumerated().map { index, scalar in
            let hanzi = scalar.properties.isIdeographic
            return Unit(id: index, glyph: String(scalar),
                        characterID: hanzi ? String(format: "U+%04X", scalar.value) : nil,
                        pinyin: hanzi ? String(syllables.next() ?? "") : "",
                        highlighted: target.contains(index))
        }
    }
}

/// Targeted synthesis hints for readings that a Mandarin voice can confuse in context.
/// Keep the original text, spaces and punctuation intact. The remaining syllables
/// are synthesized as a phrase so the voice can apply connected-speech changes.
public struct MandarinSpeechHint: Equatable, Sendable {
    public let range: NSRange
    public let ipa: String

    public static func hints(text: String, syllables: [String]) -> [Self] {
        guard text.unicodeScalars.filter(\.properties.isIdeographic).count == syllables.count else { return [] }
        var offset = 0
        var previous: Unicode.Scalar?
        var readings = syllables.makeIterator()
        var hints: [Self] = []
        for scalar in text.unicodeScalars {
            let width = scalar.utf16.count
            defer {
                offset += width
                previous = scalar
            }
            guard scalar.properties.isIdeographic, let reading = readings.next() else { continue }
            let ipa: String
            switch (scalar, reading.lowercased()) {
            case ("地", "de"), ("得", "de"): ipa = "tə"
            case ("得", "děi"): ipa = "teɪ˨˩˦"
            case ("得", "dé"): ipa = "tɤ˧˥"
            case ("着", "zhe"): ipa = "tʂə"
            case ("行", "háng"): ipa = "hɑŋ˧˥"
            case ("了", "liǎo") where text == "了" || previous == "得":
                ipa = "liaʊ˨˩˦"
            default: continue
            }
            hints.append(Self(range: NSRange(location: offset, length: width), ipa: ipa))
        }
        return hints
    }
}

public struct EntryDetail: Sendable {
    public let entry: EntrySummary
    public let gloss: String
    public let strokes: Int?
    public let radicals: String
    public let forms: [GlyphForm]
    public let readings: [Reading]
    public let variants: [Variant]
    public let japaneseForms: [Variant]
    public let phoneticComponent: String?
    public let examples: [SentenceExample]
    public let history: [HistoricalRecord]
    public let sources: [Source]

    public func readings(for system: ReadingSystem) -> [Reading] {
        readings.filter { $0.system == system }
    }

    public var mandarin: String {
        if entry.kind != .character { return entry.preview }
        return readings(for: .mandarin).map(\.value).joined(separator: " · ")
    }
}

public protocol DictionaryRepository: Sendable {
    func search(_ query: String, scope: SearchScope, limit: Int) async throws -> [EntrySummary]
    func detail(_ id: String) async throws -> EntryDetail?
    func characterBands() async throws -> [CharacterBand]
    func characters(in band: CharacterBand, offset: Int, limit: Int) async throws -> [EntrySummary]
    func characters(joyoOnly: Bool, offset: Int, limit: Int) async throws -> [EntrySummary]
    func compounds(for id: String, limit: Int) async throws -> [EntrySummary]
}

public enum DictionaryResources {
    public static func url(_ name: String, extension ext: String) -> URL? {
        Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Resources")
    }
}

public struct SoundExample: Identifiable, Sendable {
    public let id: String
    public let glyph: String
    public let historical: String
    public let modern: String
}

public struct SoundPattern: Identifiable, Sendable {
    public let id: String
    public let system: ReadingSystem
    public let historicalCoda: String
    public let modernCoda: String
    public let examples: [SoundExample]
    public let contrasts: [SoundExample]
    public let sources: [Source]
}
