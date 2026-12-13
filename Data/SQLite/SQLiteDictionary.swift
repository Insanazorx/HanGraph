import Foundation

public actor SQLiteDictionary: DictionaryRepository {
    private let db: SQLite
    private var pinyinIndex: PinyinIndex?
    private static let projection = "e.id,e.kind,e.glyph,substr(e.gloss,1,300),e.preview,e.joyo"
    private static let joyoMandarin = """
        e.kind='character' AND e.joyo=1 AND EXISTS (
            SELECT 1 FROM reading r WHERE r.entry=e.id AND r.system='mandarin'
        )
        """

    public init(url: URL? = DictionaryResources.url("Dictionary", extension: "sqlite")) throws {
        guard let url else { throw StorageError("The offline dictionary is missing.") }
        db = try SQLite(url: url, readOnly: true)
    }

    public func search(_ query: String, scope: SearchScope = .all, limit: Int = 80) throws -> [EntrySummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let key = trimmed.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let kind: SQLValue = scope.kind.map { .text($0.rawValue) } ?? .null
        // Bind exact glyphs verbatim. SQLite BINARY distinguishes compatibility codepoints.
        let normalized = key.unicodeScalars.contains(where: { $0.properties.isIdeographic })
            ? key : key.precomposedStringWithCanonicalMapping
        let tokens = normalized.replacingOccurrences(of: "u:", with: "ü")
            .split { !($0.isLetter || $0.isNumber) }.prefix(12)
        let match = tokens.map { "\"\($0)\"*" }.joined(separator: " ")
        let exact = try db.query("""
            SELECT \(Self.projection) FROM exact x JOIN entry e ON e.search_id=x.entry
            WHERE x.key=?1 AND (?2 IS NULL OR e.kind=?2)
            ORDER BY x.strength DESC,e.kind,e.priority,e.glyph,e.id LIMIT ?3
            """, [.text(normalized), kind, .integer(limit)]).map(summary)
        guard exact.count < limit, !match.isEmpty else { return exact }
        let prefix = try db.query("""
            SELECT \(Self.projection) FROM lookup JOIN entry e ON e.search_id=lookup.rowid
            WHERE lookup MATCH ?1 AND (?2 IS NULL OR e.kind=?2)
            AND NOT EXISTS (SELECT 1 FROM exact x WHERE x.key=?3 AND x.entry=e.search_id)
            ORDER BY bm25(lookup,6,3,1),e.priority,e.glyph,e.id LIMIT ?4
            """, [.text(match), kind, .text(normalized), .integer(limit - exact.count)]).map(summary)
        return exact + prefix
    }

    public func characterBands() throws -> [CharacterBand] {
        let count = try db.query("SELECT count(*) FROM entry WHERE kind='character'").first?.first?.int ?? 0
        return CharacterBand.partition(characterCount: count)
    }

    public func characters(in band: CharacterBand, offset: Int, limit: Int) throws -> [EntrySummary] {
        guard offset >= 0, offset < band.count, limit > 0 else { return [] }
        return try db.query("""
            SELECT \(Self.projection) FROM entry e WHERE kind='character'
            AND priority BETWEEN ? AND ? ORDER BY priority LIMIT ?
            """, [.integer(band.lowerRank + offset), .integer(band.upperRank), .integer(limit)]).map(summary)
    }

    /// Match StudyAnswer.isEmpty without loading full dictionary details for every card in the band.
    func reviewableCharacterIDs(in band: CharacterBand) throws -> [String] {
        try db.query("""
            SELECT e.id FROM entry e WHERE e.kind='character' AND e.priority BETWEEN ? AND ?
            AND (e.gloss<>'' OR EXISTS (
                SELECT 1 FROM reading r WHERE r.entry=e.id AND r.system='mandarin' AND r.value<>''
            )) ORDER BY e.priority
            """, [.integer(band.lowerRank), .integer(band.upperRank)]).map { $0[0].string }
    }

    public func characters(joyoOnly: Bool, offset: Int, limit: Int) throws -> [EntrySummary] {
        guard offset >= 0, limit > 0 else { return [] }
        let filter = joyoOnly ? "AND joyo=1" : ""
        return try db.query("""
            SELECT \(Self.projection) FROM entry e WHERE kind='character' \(filter)
            ORDER BY priority LIMIT ? OFFSET ?
            """, [.integer(limit), .integer(offset)]).map(summary)
    }

    public func joyoMandarinCount() throws -> Int {
        try db.query("SELECT count(*) FROM entry e WHERE \(Self.joyoMandarin)").first?.first?.int ?? 0
    }

    public func joyoMandarinEntries() throws -> [EntrySummary] {
        try db.query("""
            SELECT \(Self.projection) FROM entry e WHERE \(Self.joyoMandarin) ORDER BY e.priority
            """).map(summary)
    }

    public func dailyWords() throws -> [EntrySummary] {
        try db.query("""
            SELECT \(Self.projection) FROM daily_word w JOIN entry e ON e.id=w.entry
            ORDER BY w.occurrences DESC,e.id
            """).map(summary)
    }

    public func phoneticGroups(component: String? = nil) throws -> [PhoneticGroup] {
        let filter = component == nil ? "" : "WHERE p.component=?"
        let rows = try db.query("""
            SELECT \(Self.projection),p.component,base.preview
            FROM phonetic_component p JOIN entry e ON e.id=p.entry
            LEFT JOIN entry base ON base.id=printf('U+%04X',unicode(p.component))
            \(filter) ORDER BY e.priority
            """, component.map { [.text($0)] } ?? [])
        var groups = [PhoneticGroup]()
        let byComponent = Dictionary(grouping: rows) { $0[6].string }
        for (glyph, members) in byComponent {
            groups.append(PhoneticGroup(component: glyph, pinyin: members[0][7].string,
                                        characters: members.map(summary)))
        }
        return groups.sorted { left, right in
            if left.characters.count == right.characters.count { return left.component < right.component }
            return left.characters.count > right.characters.count
        }
    }

    public func pinyinChart(in scope: PinyinScope? = nil) throws -> PinyinChart {
        if let pinyinIndex { return pinyinIndex.chart(in: scope) }
        let rows = try db.query("""
            SELECT e.id,e.glyph,e.priority,e.joyo,r.value
            FROM entry e LEFT JOIN reading r ON r.entry=e.id AND r.system='mandarin'
            WHERE e.kind='character'
            ORDER BY e.priority,e.id
            """).map {
                PinyinIndex.Row(character: PinyinCharacter(id: $0[0].string, glyph: $0[1].string),
                                rank: $0[2].int, isJoyo: $0[3].int == 1,
                                reading: $0[4].isNull ? nil : $0[4].string)
            }
        let index = PinyinIndex(rankedRows: rows)
        pinyinIndex = index
        return index.chart(in: scope)
    }

    public func summaries(_ ids: [String]) throws -> [EntrySummary] {
        try ids.compactMap { id in
            let sql = id.hasPrefix("ex:")
                ? "SELECT id,'sentence',sentence,english,pinyin,0 FROM example_sentence WHERE id=?"
                : "SELECT \(Self.projection) FROM entry e WHERE id=?"
            return try db.query(sql, [.text(id)]).first.map(summary)
        }
    }

    public func grammarSections(for members: [EntrySummary]) throws -> [GrammarSection] {
        let classifications = try db.query("SELECT entry,category FROM grammar_entry ORDER BY ordinal")
        let names = Dictionary(uniqueKeysWithValues: classifications.map { ($0[0].string, $0[1].string) })
        let grouped = Dictionary(grouping: members) { names[$0.id] ?? "Other" }
        var seen = Set<String>()
        let order = classifications.map { $0[1].string } + ["Other"]
        return order.compactMap { title in
            guard seen.insert(title).inserted, let entries = grouped[title] else { return nil }
            return GrammarSection(title: title, entries: entries)
        }
    }

    public func compounds(for id: String, limit: Int = 40) throws -> [EntrySummary] {
        try db.query("""
            SELECT \(Self.projection) FROM compound c JOIN entry e ON e.search_id=c.word
            WHERE c.character=? ORDER BY e.priority,e.glyph,e.id LIMIT ?
            """, [.text(id), .integer(limit)]).map(summary)
    }

    public func wordCharacters(for id: String) throws -> [WordCharacter] {
        guard let word = try summaries([id]).first, word.isHanziWord else { return [] }
        let characters = word.glyph.unicodeScalars.map { scalar in
            (glyph: String(scalar), id: String(format: "U+%04X", scalar.value))
        }
        let entries = try summaries(Array(Set(characters.map(\.id))))
        let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        return characters.enumerated().map { position, character in
            WordCharacter(id: position, glyph: character.glyph, entry: byID[character.id])
        }
    }

    public func sources() throws -> [Source] {
        try db.query("SELECT id,title,version,license,url,credit FROM source ORDER BY title").map {
            Source(id: $0[0].string, title: $0[1].string, version: $0[2].string, license: $0[3].string,
                   url: $0[4].string.isEmpty ? nil : URL(string: $0[4].string), credit: $0[5].string)
        }
    }

    public func detail(_ id: String) throws -> EntryDetail? {
        let key: [SQLValue] = [.text(id)]
        if id.hasPrefix("ex:") {
            guard let entry = try summaries([id]).first else { return nil }
            let result = try examples(for: entry)
            return EntryDetail(entry: entry, gloss: entry.gloss, strokes: nil, radicals: "",
                               forms: [], readings: [], variants: [], japaneseForms: [], phoneticComponent: nil,
                               examples: result.sentences, history: [],
                               sources: try sources().filter { result.sources.contains($0.id) })
        }
        guard let record = try db.query("""
            SELECT \(Self.projection),e.gloss,e.strokes,e.radicals,e.source FROM entry e WHERE id=?
            """, key).first else { return nil }
        let forms = try db.query("SELECT glyph,role,source FROM form WHERE entry=? ORDER BY role", key).map {
            GlyphForm(glyph: $0[0].string, role: $0[1].string, source: $0[2].string)
        }
        let readings = try db.query("""
            SELECT system,value,property,source FROM reading WHERE entry=? ORDER BY system,ordinal
            """, key).compactMap { row -> Reading? in
                guard let system = ReadingSystem(rawValue: row[0].string) else { return nil }
                return Reading(system: system, value: row[1].string, property: row[2].string, source: row[3].string)
            }
        let variants = try db.query("""
            SELECT v.target,e.glyph,v.property,v.source FROM variant v JOIN entry e ON e.id=v.target
            WHERE v.entry=?1
            UNION
            SELECT v.entry,e.glyph,
              CASE v.property WHEN 'kSimplifiedVariant' THEN 'kTraditionalVariant'
                WHEN 'kTraditionalVariant' THEN 'kSimplifiedVariant'
                WHEN 'kCompatibilityVariant' THEN 'compatibilityInverse'
                WHEN 'kJapaneseNewVariant' THEN 'kJapaneseOldVariant'
                WHEN 'kJapaneseOldVariant' THEN 'kJapaneseNewVariant' ELSE v.property END,
              v.source FROM variant v JOIN entry e ON e.id=v.entry WHERE v.target=?1
            ORDER BY 3,2
            """, key).map {
                Variant(target: $0[0].string, glyph: $0[1].string, property: $0[2].string, source: $0[3].string)
            }
        var japaneseForms: [Variant] = []
        var component: String?
        if record[1].string == "character" {
            var targets = Set<String>()
            japaneseForms = try db.query("""
                SELECT DISTINCT j.target,e.glyph,j.evidence,j.source FROM japanese_form j
                JOIN entry e ON e.id=j.target WHERE j.entry=? ORDER BY e.glyph,j.evidence
                """, key).filter { targets.insert($0[0].string).inserted }.map {
                    Variant(target: $0[0].string, glyph: $0[1].string, property: $0[2].string, source: $0[3].string)
                }
            component = try db.query("SELECT component FROM phonetic_component WHERE entry=?", key).first?.first?.string
        }
        let history = try historicalRecords(for: id)
        var sourceIDs = Set(forms.map(\.source) + readings.map(\.source) + variants.map(\.source)
                            + history.map(\.source) + [record[9].string])
        sourceIDs.formUnion(japaneseForms.map(\.source))
        if component != nil { sourceIDs.insert("mmh") }
        let result = try examples(for: summary(record))
        sourceIDs.formUnion(result.sources)
        return EntryDetail(entry: summary(record), gloss: record[6].string,
                           strokes: record[7].isNull ? nil : record[7].int, radicals: record[8].string,
                           forms: forms, readings: readings, variants: variants,
                           japaneseForms: japaneseForms, phoneticComponent: component,
                           examples: result.sentences, history: history,
                           sources: try sources().filter { sourceIDs.contains($0.id) })
    }

    private func examples(for entry: EntrySummary) throws -> (sentences: [SentenceExample], sources: Set<String>) {
        guard entry.kind != .character else { return ([], []) }
        let standalone = entry.kind == .sentence
        let columns = "s.id,s.sentence,s.pinyin,s.english,s.source,s.chinese_id,s.chinese_author,s.english_id,s.english_author"
        let sql = standalone
            ? "SELECT \(columns),0 FROM example_sentence s WHERE s.id=?"
            : """
              SELECT \(columns),x.start FROM entry_example x JOIN example_sentence s ON s.id=x.example
              WHERE x.entry=? ORDER BY x.ordinal
              """
        let rows = try db.query(sql, [.text(entry.id)])
        var sources = Set(rows.map { $0[4].string })
        if !rows.isEmpty { sources.formUnion(["example-pinyin", "cedict"]) }
        let sentences = rows.map { row in
            let start = row[9].int
            let length = standalone ? 0 : entry.glyph.unicodeScalars.count
            let credits = [5, 7].compactMap { i in
                row[i + 1].isNull ? nil : SentenceExample.Credit(id: row[i].int, author: row[i + 1].string)
            }
            return SentenceExample(id: row[0].string, text: row[1].string, pinyin: row[2].string,
                                   translation: row[3].string, target: start..<(start + length), credits: credits)
        }
        return (sentences, sources)
    }

    public func soundAssessment(for detail: EntryDetail) throws -> SoundAssessment {
        let patterns = try soundPatterns(for: detail.entry.id)
        let direct = detail.history.filter { $0.system == "baxter" }
        guard detail.entry.isJoyo, !detail.readings(for: .mandarin).isEmpty else {
            return SoundAssessment(patterns: patterns, comparisons: [], history: direct,
                                   historicalVariant: nil, sources: detail.sources)
        }

        var history = direct
        var historicalVariant: Variant?
        if history.isEmpty {
            let older = detail.variants.filter { $0.property == "kJapaneseOldVariant" && $0.source == "unihan-18-jp" }
            if older.count == 1, let variant = older.first {
                history = try historicalRecords(for: variant.target).filter { $0.system == "baxter" }
                if !history.isEmpty { historicalVariant = variant }
            }
        }

        let catalog = try sources()
        let historySources = Set(history.map(\.source))
        let sources = detail.sources + catalog.filter { source in
            historySources.contains(source.id) && !detail.sources.contains { $0.id == source.id }
        }
        let comparisons = CodaComparison.systems.map { system in
            let outcome: CodaAssessment.Outcome = patterns.contains { $0.system == system } ? .documented
                : CodaComparison.outcome(for: system, detail: detail, history: history, catalog: catalog)
            return CodaAssessment(system: system, outcome: outcome)
        }
        return SoundAssessment(patterns: patterns, comparisons: comparisons, history: history,
                               historicalVariant: historicalVariant, sources: sources)
    }

    private func historicalRecords(for id: String) throws -> [HistoricalRecord] {
        try db.query("""
            SELECT system,value,reference,source FROM historical WHERE entry=? ORDER BY system,value,reference
            """, [.text(id)]).map {
                HistoricalRecord(system: $0[0].string, value: $0[1].string, reference: $0[2].string, source: $0[3].string)
            }
    }

    public func soundPatterns(for entry: String) throws -> [SoundPattern] {
        let rules = try db.query("""
            SELECT p.id,p.system,p.coda_from,p.coda_to,p.source FROM pattern p
            WHERE EXISTS (SELECT 1 FROM pattern_example x
                WHERE x.pattern=p.id AND x.entry=? AND x.contrast=0)
            ORDER BY p.id
            """, [.text(entry)])
        guard !rules.isEmpty else { return [] }
        let catalog = try sources()
        return try rules.compactMap { rule in
            guard let system = ReadingSystem(rawValue: rule[1].string) else { return nil }
            let rows = try db.query("""
                SELECT e.id,e.glyph,x.historical_value,x.modern_value,x.contrast,h.source,r.source
                FROM pattern_example x JOIN entry e ON e.id=x.entry
                JOIN historical h ON h.entry=x.entry AND h.system=x.historical_system
                  AND h.value=x.historical_value AND h.reference=x.historical_reference
                JOIN reading r ON r.entry=x.entry AND r.system=x.modern_system AND r.value=x.modern_value
                WHERE x.pattern=? ORDER BY x.contrast,x.ordinal
                """, [.text(rule[0].string)])
            let sources = Set(rows.flatMap { [$0[5].string, $0[6].string] } + [rule[4].string])
            func example(_ row: [SQLValue]) -> SoundExample {
                SoundExample(id: row[0].string, glyph: row[1].string, historical: row[2].string, modern: row[3].string)
            }
            return SoundPattern(id: rule[0].string, system: system, historicalCoda: rule[2].string,
                                modernCoda: rule[3].string, examples: rows.filter { $0[4].int == 0 }.map(example),
                                contrasts: rows.filter { $0[4].int == 1 }.map(example),
                                sources: catalog.filter { sources.contains($0.id) })
        }
    }

    private func summary(_ row: [SQLValue]) -> EntrySummary {
        EntrySummary(id: row[0].string, kind: EntryKind(rawValue: row[1].string) ?? .word,
                     glyph: row[2].string, gloss: row[3].string, preview: row[4].string, isJoyo: row[5].int == 1)
    }
}
