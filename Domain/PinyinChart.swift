import Foundation

public enum PinyinTone: Int, CaseIterable, Hashable, Sendable {
    case first = 1, second, third, fourth, neutral
}

public struct PinyinSyllable: Hashable, Sendable {
    public static let initials = ["", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h",
                                  "j", "q", "x", "zh", "ch", "sh", "r", "z", "c", "s"]
    public static let finals = [
        "a", "o", "e", "ê", "i", "u", "ü", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "ong", "er",
        "ia", "ie", "iao", "iou", "ian", "in", "iang", "ing", "iong",
        "ua", "uo", "uai", "uei", "uan", "uen", "uang", "ueng", "üe", "üan", "ün"
    ]

    public let initial: String
    public let final: String

    public init(initial: String, final: String) {
        self.initial = initial
        self.final = final
    }

    // Y and W are orthographic spellings for these finals with no consonant initial.
    fileprivate static let zeroSpellings = [
        "yi": "i", "ya": "ia", "ye": "ie", "yai": "iai", "yo": "io", "yao": "iao",
        "you": "iou", "yan": "ian", "yin": "in", "yang": "iang", "ying": "ing", "yong": "iong",
        "yu": "ü", "yue": "üe", "yuan": "üan", "yun": "ün",
        "wu": "u", "wa": "ua", "wo": "uo", "wai": "uai", "wei": "uei", "wan": "uan",
        "wen": "uen", "wang": "uang", "weng": "ueng"
    ]
    private static let zeroFinals = Dictionary(uniqueKeysWithValues: zeroSpellings.map { ($0.value, $0.key) })
    fileprivate static let shortened = ["iou": "iu", "uei": "ui", "uen": "un"]
    fileprivate static let expanded = Dictionary(uniqueKeysWithValues: shortened.map { ($0.value, $0.key) })
    fileprivate static let palatals: Set<String> = ["j", "q", "x"]

    public var spelling: String {
        if initial.isEmpty { return Self.zeroFinals[final] ?? final }
        if Self.palatals.contains(initial), final.hasPrefix("ü") {
            return initial + "u" + final.dropFirst()
        }
        return initial + (Self.shortened[final] ?? final)
    }
}

public struct PinyinQuery: Hashable, Sendable {
    public let syllable: PinyinSyllable
    public let tone: PinyinTone?

    public init?(_ text: String) {
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "u:", with: "ü")
            .replacingOccurrences(of: "v", with: "ü")
        let numericTone = input.last.flatMap { digit -> PinyinTone? in
            guard let number = digit.wholeNumberValue, digit.isASCII else { return nil }
            return PinyinTone(rawValue: number == 0 ? 5 : number)
        }
        if numericTone != nil { input.removeLast() }

        var accentTone: PinyinTone?
        var base = String.UnicodeScalarView()
        for scalar in input.decomposedStringWithCanonicalMapping.unicodeScalars {
            if let mark = Self.toneMarks[scalar.value] {
                guard accentTone == nil else { return nil }
                accentTone = mark
            } else {
                base.append(scalar)
            }
        }
        let letters = String(base).precomposedStringWithCanonicalMapping
        guard !letters.isEmpty, letters.allSatisfy("abcdefghijklmnopqrstuvwxyzüê".contains) else { return nil }
        if let numericTone, let accentTone, numericTone != accentTone { return nil }
        tone = numericTone ?? accentTone

        let zeroSpelling = letters.hasPrefix("yü") ? "yu" + letters.dropFirst(2) : letters
        if let final = PinyinSyllable.zeroSpellings[zeroSpelling] {
            syllable = PinyinSyllable(initial: "", final: final)
        } else if Self.syllabicConsonants.contains(letters) {
            syllable = PinyinSyllable(initial: "", final: letters)
        } else {
            let initial = Self.longestInitials.first { letters.hasPrefix($0) } ?? ""
            var final = String(letters.dropFirst(initial.count))
            guard !final.isEmpty, !final.hasPrefix("y"), !final.hasPrefix("w") else { return nil }
            if PinyinSyllable.palatals.contains(initial), final.hasPrefix("u") {
                final = "ü" + final.dropFirst()
            }
            final = PinyinSyllable.expanded[final] ?? final
            syllable = PinyinSyllable(initial: initial, final: final)
        }
    }

    private static let toneMarks: [UInt32: PinyinTone] = [
        0x0304: .first, 0x0301: .second, 0x030C: .third, 0x0300: .fourth
    ]
    private static let longestInitials = ["zh", "ch", "sh"] + PinyinSyllable.initials.filter { $0.count == 1 }
    private static let syllabicConsonants: Set<String> = ["m", "n", "ng", "hm", "hng", "r"]
}

public enum PinyinCollection: Hashable, Codable, Sendable {
    case saved(String)
    case joyo
    case joyoMandarin
    case knownJapanese
    case frequency(Int)
}

public struct PinyinScope: Sendable {
    public var entries: Set<String> = []
    public var joyo = false
    public var joyoMandarin = false
    public var frequency: [ClosedRange<Int>] = []

    public init() {}
}

public struct PinyinCharacter: Identifiable, Hashable, Sendable {
    public let id: String
    public let glyph: String
}

public struct PinyinChart: Sendable {
    public let characterCount: Int
    public let available: [String: Set<String>]
    public let finals: [String]

    fileprivate let characters: [PinyinCharacter]
    fileprivate let index: [PinyinSyllable: [PinyinTone: [Int]]]
    fileprivate let scope: Set<Int>?

    public func matches(_ syllable: PinyinSyllable, tone: PinyinTone? = nil) -> [PinyinTone: [PinyinCharacter]] {
        guard let tones = index[syllable] else { return [:] }
        var matches: [PinyinTone: [PinyinCharacter]] = [:]
        for (readingTone, positions) in tones where tone == nil || tone == readingTone {
            let hits = positions
                .filter { scope?.contains($0) ?? true }
                .map { characters[$0] }
            if !hits.isEmpty { matches[readingTone] = hits }
        }
        return matches
    }
}

struct PinyinIndex {
    struct Row {
        let character: PinyinCharacter
        let rank: Int
        let isJoyo: Bool
        let reading: String?
    }

    private let characters: [PinyinCharacter]
    private let ranks: [Int]
    private let joyo: Set<Int>
    private let joyoMandarin: Set<Int>
    private let index: [PinyinSyllable: [PinyinTone: [Int]]]
    private let finals: [String]

    init(rankedRows: [Row]) {
        var characters: [PinyinCharacter] = []
        var ranks: [Int] = []
        var joyo: Set<Int> = []
        var joyoMandarin: Set<Int> = []
        var matches: [PinyinSyllable: [PinyinTone: Set<Int>]] = [:]
        for row in rankedRows {
            if characters.last?.id != row.character.id {
                characters.append(row.character)
                ranks.append(row.rank)
            }
            let position = characters.count - 1
            if row.isJoyo {
                joyo.insert(position)
                if row.reading != nil { joyoMandarin.insert(position) }
            }
            if let reading = row.reading, let key = PinyinQuery(reading) {
                // The bundled Unihan readings use unmarked spelling for the neutral tone.
                matches[key.syllable, default: [:]][key.tone ?? .neutral, default: []].insert(position)
            }
        }

        self.characters = characters
        self.ranks = ranks
        self.joyo = joyo
        self.joyoMandarin = joyoMandarin
        index = matches.mapValues { tones in tones.mapValues { $0.sorted() } }
        let additional = Set(matches.keys.map(\.final)).subtracting(PinyinSyllable.finals)
        finals = PinyinSyllable.finals + additional.sorted()
    }

    func chart(in scope: PinyinScope?) -> PinyinChart {
        let positions = scope.map { selection in
            Set(characters.indices.filter { position in
                selection.entries.contains(characters[position].id)
                    || (selection.joyo && joyo.contains(position))
                    || (selection.joyoMandarin && joyoMandarin.contains(position))
                    || selection.frequency.contains { $0.contains(ranks[position]) }
            })
        }
        var available: [String: Set<String>] = [:]
        for (syllable, tones) in index {
            if let positions, !tones.values.contains(where: { $0.contains(where: positions.contains) }) { continue }
            available[syllable.initial, default: []].insert(syllable.final)
        }
        return PinyinChart(characterCount: positions?.count ?? characters.count, available: available, finals: finals,
                           characters: characters, index: index, scope: positions)
    }
}
