import Foundation
import Testing
import HanGraphCore
import CSQLite

struct DictionaryTests {
    @Test func speechHintsFollowTheReadingAndUTF16Position() {
        let hints = MandarinSpeechHint.hints(text: "𠮷，地得行着", syllables: ["jí", "de", "děi", "háng", "zhe"])
        #expect(hints.map(\.range.location) == [3, 4, 5, 6])
        #expect(hints.map(\.ipa) == ["tə", "teɪ˨˩˦", "hɑŋ˧˥", "tʂə"])
        #expect(MandarinSpeechHint.hints(text: "地行着了", syllables: ["dì", "xíng", "zháo", "le"]).isEmpty)
        #expect(MandarinSpeechHint.hints(text: "地图", syllables: ["de"]).isEmpty)
        #expect(MandarinSpeechHint.hints(text: "得了", syllables: ["de", "liǎo"]).last?.ipa == "liaʊ˨˩˦")
    }

    @Test func dailyWordsCoverEveryCalendarDayAndExcludeParticles() async throws {
        let db = try SQLiteDictionary()
        let words = try await db.dailyWords()
        #expect(words.count == 1000)
        #expect(Set(words.map(\.glyph)).count == words.count)
        #expect(words.allSatisfy { $0.kind == .word && !$0.gloss.isEmpty && !$0.preview.isEmpty })
        #expect(words.first?.glyph == "知道")
        let zone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        for month in 1...12 {
            let now = try #require(calendar.date(from: DateComponents(year: 2028, month: month, day: 1, hour: 8)))
            let scheduled = DailyWord.upcoming(words, after: now, timeZone: zone)
            #expect(Set(scheduled.map(\.day)) == Set(1...31))
            let days = try #require(calendar.range(of: .day, in: .month, for: now))
            let inMonth = scheduled.filter { calendar.isDate($0.date, equalTo: now, toGranularity: .month) }
            #expect(inMonth.count == days.count)
            #expect(Set(inMonth.map(\.entry.id)).count == days.count)
            #expect(scheduled.allSatisfy { calendar.component(.hour, from: $0.date) == 9 && $0.date > now })
            #expect(scheduled.allSatisfy { word in
                word.title.contains(word.entry.glyph) && word.title.contains(word.entry.preview)
                    && !word.meaning.contains("\n") && !word.meaning.isEmpty
            })
        }
        let today = try #require(calendar.date(from: DateComponents(year: 2028, month: 1, day: 31, hour: 10)))
        let next = DailyWord.upcoming(words, after: today, timeZone: zone)
        let slot = try #require(next.first { $0.day == 31 })
        #expect(calendar.component(.month, from: slot.date) == 3)
    }

    @Test func wordReadingsUseMarkedMandarinAcrossScreens() async throws {
        let db = try SQLiteDictionary()
        let compounds = try await db.compounds(for: "U+56FD")
        let word = try #require(compounds.first { $0.glyph == "中国" })
        #expect(word.preview == "Zhōng guó")
        let detail = try #require(await db.detail(word.id))
        #expect(detail.mandarin == word.preview)
        #expect(StudyAnswer(for: detail).mandarin == "Zhōng guó")
        #expect(detail.readings(for: .mandarin).first?.value == "Zhong1 guo2")
        let green = try #require(await db.search("lü4 se4", scope: .words).first { $0.glyph == "绿色" })
        #expect(green.preview == "lǜ sè")
    }

    @Test func phoneticGroupsAndJapaneseVariantsUseExactForms() async throws {
        let db = try SQLiteDictionary()
        let groups = try await db.phoneticGroups()
        let qing = try #require(groups.first { $0.component == "青" })
        #expect(qing.matches("qing1"))
        #expect(qing.matches("情"))
        #expect(qing.characters.prefix(3).map(\.glyph) == ["情", "请", "清"])
        #expect(Set(qing.characters.map(\.id)).count == qing.characters.count)
        #expect(try await db.detail("U+60C5")?.phoneticComponent == "青")
        #expect(try await db.phoneticGroups(component: "青").first?.characters == qing.characters)
        #expect(try await db.detail("U+56FE")?.japaneseForms.map(\.glyph) == ["図"])
        #expect(try await db.detail("U+6C49")?.japaneseForms.map(\.glyph) == ["漢"])
        #expect(try await db.detail("U+53D1")?.japaneseForms.map(\.glyph) == ["発", "髪"])
        #expect(try await db.detail("U+56FD")?.japaneseForms.map(\.glyph) == ["国"])
    }

    @Test func wordCharactersKeepSpellingOrderAndRepeatedGlyphs() async throws {
        let dictionary = try SQLiteDictionary()
        let country = try #require(await dictionary.search("zhong1 guo2", scope: .words).first { $0.glyph == "中国" })
        let spelling = try await dictionary.wordCharacters(for: country.id)
        #expect(spelling.map(\.glyph) == ["中", "国"])
        #expect(spelling.map(\.entry?.id) == ["U+4E2D", "U+56FD"])
        let everyone = try #require(await dictionary.search("ren2 ren2", scope: .words).first { $0.glyph == "人人" })
        let repeated = try await dictionary.wordCharacters(for: everyone.id)
        #expect(repeated.map(\.glyph) == ["人", "人"])
        #expect(repeated.map(\.id) == [0, 1])
        #expect(repeated.allSatisfy { $0.entry?.id == "U+4EBA" })
        let mixed = try #require(await dictionary.search("110", scope: .words).first { $0.glyph == "110" })
        #expect(!mixed.isHanziWord)
        #expect(try await dictionary.wordCharacters(for: mixed.id).isEmpty)
    }

    @Test func pinyinChartNormalizesOrthographicAlternants() throws {
        for (inputs, initial, final, spelling, tone) in [
            (["guó", "guo2", "guo\u{0301}"], "g", "uo", "guo", PinyinTone.second),
            (["lǜ", "lv4", "lu:4"], "l", "ü", "lü", .fourth),
            (["jùn", "jün4", "jvn4"], "j", "ün", "jun", .fourth),
            (["yuè", "üe4", "yue4"], "", "üe", "yue", .fourth),
            (["yǒu", "iou3", "you3"], "", "iou", "you", .third),
            (["wèi", "uei4", "wei4"], "", "uei", "wei", .fourth),
            (["zhūn", "zhuen1", "zhun1"], "zh", "uen", "zhun", .first),
            (["liú", "liou2", "liu2"], "l", "iou", "liu", .second),
            (["ma0", "ma5"], "m", "a", "ma", .neutral),
        ] {
            for input in inputs {
                let key = try #require(PinyinQuery(input))
                #expect(key.syllable == PinyinSyllable(initial: initial, final: final))
                #expect(key.syllable.spelling == spelling)
                #expect(key.tone == tone)
            }
        }
        #expect(PinyinQuery("ma")?.tone == nil)
        #expect(PinyinQuery("hng")?.syllable.initial == "")
        #expect(PinyinQuery("lù")?.syllable != PinyinQuery("lǜ")?.syllable)
        for invalid in ["guó4", "guo7", "xi an", "zh", "國"] {
            #expect(PinyinQuery(invalid) == nil)
        }
    }

    @Test func pinyinChartFiltersAndRanksWithoutDroppingPolyphonicReadings() async throws {
        let dictionary = try SQLiteDictionary()
        let chart = try await dictionary.pinyinChart()
        let bands = try await dictionary.characterBands()
        #expect(chart.characterCount == bands.reduce(0) { $0 + $1.count })
        let ma = try #require(PinyinQuery("ma")).syllable
        let groups = chart.matches(ma)
        #expect(groups[.neutral]?.first?.glyph == "么")
        #expect(groups[.neutral]?.contains { $0.glyph == "吗" } == true)
        #expect(groups[.third]?.first?.glyph == "马")
        #expect(groups[.first]?.contains { $0.glyph == "妈" } == true)
        #expect(groups[.neutral]?.contains { $0.glyph == "妈" } == true)
        for reading in ["xing2", "hang2"] {
            let query = try #require(PinyinQuery(reading))
            #expect(chart.matches(query.syllable, tone: query.tone)[.second]?.contains { $0.glyph == "行" } == true)
        }

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let user = try UserStore(url: temp.appendingPathComponent("Progress.sqlite"))
        let first = try #require(await user.createList("First"))
        let second = try #require(await user.createList("Second"))
        let word = try #require(await dictionary.search("zhong1 guo2", scope: .words).first)
        try await user.setMembership(first, entry: "U+56FD", included: true)
        try await user.setMembership(second, entry: "U+56FD", included: true)
        try await user.setMembership(second, entry: "U+570B", included: true)
        try await user.setMembership(second, entry: word.id, included: true)
        var scope = PinyinScope()
        scope.entries = try await user.entries(inAnyOf: [first, second])
        let scoped = try await dictionary.pinyinChart(in: scope)
        let guo = try #require(PinyinQuery("guo2")).syllable
        #expect(scoped.characterCount == 2)
        #expect(scoped.available == ["g": ["uo"]])
        #expect(scoped.matches(guo, tone: .second)[.second]?.map(\.glyph) == ["国", "國"])
        #expect(scoped.matches(ma).isEmpty)

        try await user.deleteList(second)
        scope.entries = try await user.entries(inAnyOf: [first, second])
        scope.frequency = [1...249]
        let refreshed = try await dictionary.pinyinChart(in: scope)
        #expect(refreshed.characterCount == 249)
        #expect(refreshed.matches(guo, tone: .second)[.second]?.map(\.glyph) == ["国"])
        scope.joyoMandarin = true
        let combined = try await dictionary.pinyinChart(in: scope)
        #expect(combined.characterCount > 2_136)
        #expect(combined.characterCount < 2_136 + 249)
        let empty = try await dictionary.pinyinChart(in: PinyinScope())
        #expect(empty.characterCount == 0)
        #expect(empty.available.isEmpty)
    }

    @Test func readingsAndVariants() async throws {
        let db = try SQLiteDictionary()
        for query in ["國", "国", "guó", "guo2", "gwok3", "gwok", "コク", "koku", "quốc", "quoc", "국"] {
            let results = try await db.search(query, scope: .characters, limit: 80)
            #expect(results.contains { $0.id == "U+570B" } || results.contains { $0.id == "U+56FD" },
                    "Expected 國 or 国 for \(query)")
        }
        let traditional = try #require(await db.search("國", scope: .characters).first)
        let simplified = try #require(await db.search("国", scope: .characters).first)
        #expect(traditional.id == "U+570B")
        #expect(simplified.id == "U+56FD")
        let detail = try #require(await db.detail(traditional.id))
        #expect(detail.variants.contains { $0.target == simplified.id })
        #expect(detail.readings(for: .korean).map(\.value).contains("국"))
        #expect(detail.readings(for: .vietnamese).map(\.value).contains("quốc"))
        #expect(Set(detail.readings.map(\.source)).isSubset(of: Set(detail.sources.map(\.id))))
    }

    @Test func mandarinFrequencyBandsCoverTheDictionaryInOrder() async throws {
        let db = try SQLiteDictionary()
        let bands = try await db.characterBands()
        #expect(Array(bands.prefix(5)).map(\.lowerRank) == [1, 100, 250, 500, 1001])
        #expect(Array(bands.prefix(5)).map(\.upperRank) == [99, 249, 499, 1000, 1500])

        var listed: [String] = []
        for band in bands {
            let entries = try await db.characters(in: band, offset: 0, limit: 1000)
            #expect(entries.count == band.count)
            listed += entries.map(\.id)
        }
        let all = try await db.characters(joyoOnly: false, offset: 0, limit: 100_000)
        #expect(listed == all.map(\.id))
        #expect(Set(listed).count == listed.count)
        #expect(all.prefix(3).map(\.glyph) == ["我", "的", "你"])

        let boundary = try #require(bands.first { $0.lowerRank == 500 })
        let last = try await db.characters(in: boundary, offset: 500, limit: 20)
        #expect(last.map(\.glyph) == ["广"])
        #expect(try await db.characters(in: boundary, offset: 501, limit: 20).isEmpty)
    }

    @Test func joyoMandarinListKeepsExactGlyphsInMandarinFrequencyOrder() async throws {
        let db = try SQLiteDictionary()
        let joyo = try await db.characters(joyoOnly: true, offset: 0, limit: 3000)
        let shared = try await db.joyoMandarinEntries()
        #expect(shared == joyo)
        #expect(shared.count == 2136)
        #expect(try await db.joyoMandarinCount() == shared.count)
        #expect(shared.contains { $0.glyph == "𠮟" })
        #expect(!shared.contains { $0.glyph == "叱" })
    }

    @Test func kunYomiIsRemovedWhileOnYomiRemainsSearchable() async throws {
        let db = try SQLiteDictionary()
        let detail = try #require(await db.detail("U+570B"))
        #expect(!detail.readings.contains { $0.value == "くに" || $0.value == "KUNI" })
        let kana = try await db.search("くに", scope: .characters)
        let romaji = try await db.search("kuni", scope: .characters)
        #expect(!(kana + romaji).contains { $0.id == "U+570B" || $0.id == "U+56FD" })
        #expect(try await db.search("コク", scope: .characters).contains { $0.id == "U+570B" })
    }

    @Test func japaneseFormsKeepSeparateIdentities() async throws {
        let db = try SQLiteDictionary()
        let results = try await db.search("図", scope: .characters)
        #expect(results.first?.glyph == "図")
        #expect(results.contains { $0.glyph == "圖" })
        let detail = try #require(await db.detail("U+56F3"))
        #expect(detail.variants.contains { $0.glyph == "圖" && $0.source == "unihan-18-jp" })
    }

    @Test func lexicalSensesAndPolyphony() async throws {
        let db = try SQLiteDictionary()
        for query in ["中國", "中国", "zhong1 guo2", "zhōng guó", "zhongguo"] {
            let results = try await db.search(query, scope: .words, limit: 20)
            #expect(results.contains { $0.glyph == "中国" })
        }
        let lexeme = try #require(await db.search("中國", scope: .words).first)
        let detail = try #require(await db.detail(lexeme.id))
        #expect(detail.forms.contains { $0.glyph == "中國" && $0.role == "traditional" })
        #expect(Set(detail.sources.map(\.id)).isSuperset(of: ["cedict", "example-pinyin", "tatoeba"]))
        #expect(detail.forms.allSatisfy { $0.source == "cedict" })
        #expect(detail.examples.count >= 2)
        for example in detail.examples {
            #expect(example.units.filter(\.highlighted).map(\.glyph).joined() == "中国")
            #expect(example.units.filter(\.highlighted).map(\.pinyin) == ["zhōng", "guó"])
        }
        #expect(detail.examples.contains { $0.credits.count == 2 })
        let readingOne = try await db.search("xing2", scope: .characters)
        let readingTwo = try await db.search("hang2", scope: .characters)
        #expect(readingOne.contains { $0.glyph == "行" })
        #expect(readingTwo.contains { $0.glyph == "行" })
        let matches = try await db.search("law enforcement", scope: .words)
        #expect(matches.contains { $0.glyph == "110" })
    }

    @Test func evidenceRequiresAnExplicitPair() async throws {
        let db = try SQLiteDictionary()
        let patterns = try await db.soundPatterns(for: "U+570B")
        #expect(Set(patterns.map(\.system)) == [.cantonese, .korean, .on, .vietnamese])
        let korean = try #require(patterns.first { $0.system == .korean })
        #expect(korean.examples.map(\.modern) == ["국", "목", "죽", "학"])
        #expect(korean.contrasts.map(\.modern) == ["일"])
        #expect(Set(korean.sources.map(\.id)) == ["phono-ml", "unihan", "ito-feldman"])
        #expect(try await db.soundPatterns(for: "U+56FD").isEmpty)
        let japanese = try #require(patterns.first { $0.system == .on })
        #expect(japanese.examples.map(\.modern) == ["コク", "カク", "セキ"])
        #expect(japanese.sources.contains { $0.id == "heffernan" })

        let vietnamese = try #require(patterns.first { $0.system == .vietnamese })
        #expect(vietnamese.examples.map(\.modern) == ["quốc", "mộc", "trúc", "bạch"])
        #expect(vietnamese.sources.contains { $0.id == "kirby-alves" })

        let dental = try await db.soundPatterns(for: "U+65E5")
        #expect(Set(dental.map(\.system)) == [.korean, .on, .vietnamese])
        #expect(dental.allSatisfy { $0.historicalCoda == "−t" })
        #expect(dental.first { $0.system == .korean }?.modernCoda == "−ㄹ")
    }

    @Test func joyoComparisonsPreserveHistoricalAndReadingEvidence() async throws {
        let db = try SQLiteDictionary()
        let mountain = try #require(await db.detail("U+5C71"))
        let assessment = try await db.soundAssessment(for: mountain)
        #expect(assessment.patterns.isEmpty)
        #expect(assessment.historicalVariant == nil)
        #expect(assessment.history.contains { $0.value == "srean" && $0.source == "phono-ml" })
        let matches = assessment.comparisons.compactMap { comparison -> CodaMatch? in
            if case .proposed(let match) = comparison.outcome { return match }
            return nil
        }
        #expect(matches.map(\.historicalCoda) == ["−n", "−n", "−n"])
        #expect(matches.map(\.modernEndings) == ["−ㄴ", "−n", "−ン"])
        #expect(matches.map(\.source.id) == ["ito-2014", "kirby-alves", "heffernan"])

        let song = try #require(await db.detail("U+6B4C"))
        let songAssessment = try await db.soundAssessment(for: song)
        if case .proposed(let match) = songAssessment.comparisons.first(where: { $0.system == .korean })?.outcome {
            #expect(match.historicalCoda == "∅")
            #expect(match.modernEndings == "∅")
        } else {
            Issue.record("Expected an open-syllable match for 歌.")
        }

        let country = try #require(await db.detail("U+56FD"))
        let olderForm = try await db.soundAssessment(for: country)
        #expect(country.history.allSatisfy { $0.system != "baxter" })
        #expect(olderForm.historicalVariant?.glyph == "國")
        #expect(olderForm.history.contains { $0.value == "kwok" })
        #expect(olderForm.patterns.isEmpty)
        #expect(olderForm.sources.contains { $0.id == "phono-ml" })
        #expect(olderForm.comparisons.contains { if case .missingReading = $0.outcome { true } else { false } })

        let field = try #require(await db.detail("U+7551"))
        let withoutHistory = try await db.soundAssessment(for: field)
        #expect(withoutHistory.history.isEmpty)
        #expect(withoutHistory.comparisons.contains { if case .missingHistory = $0.outcome { true } else { false } })

        let make = try #require(await db.detail("U+4F5C"))
        let ambiguous = try await db.soundAssessment(for: make)
        let korean = try #require(ambiguous.comparisons.first { $0.system == .korean })
        guard case .ambiguous = korean.outcome else {
            Issue.record("Expected ambiguity for 作 with distinct historical endings.")
            return
        }
    }

    @Test func joyoAssessmentCoversEveryEntryAndLanguage() async throws {
        let db = try SQLiteDictionary()
        let entries = try await db.joyoMandarinEntries()
        var withHistory = 0
        var withVariant = 0
        var withMatches = 0
        var withAllThreeMatches = 0
        var counts = [ReadingSystem: Int]()
        for entry in entries {
            let detail = try #require(await db.detail(entry.id))
            let assessment = try await db.soundAssessment(for: detail)
            #expect(assessment.comparisons.map(\.system) == [.korean, .vietnamese, .on])
            if !assessment.history.isEmpty { withHistory += 1 }
            if assessment.historicalVariant != nil { withVariant += 1 }
            let matches = assessment.comparisons.filter {
                switch $0.outcome {
                case .documented, .proposed: true
                default: false
                }
            }
            if !matches.isEmpty { withMatches += 1 }
            if matches.count == 3 { withAllThreeMatches += 1 }
            for match in matches { counts[match.system, default: 0] += 1 }
        }
        print("Jōyō phonology: \(entries.count) entries, \(withHistory) with reconstructions, \(withVariant) from old forms, "
              + "\(withMatches) with ≥1 match, \(withAllThreeMatches) with all three. "
              + "Korean \(counts[.korean, default: 0]), Vietnamese \(counts[.vietnamese, default: 0]), "
              + "Japanese \(counts[.on, default: 0]).")
        #expect(withHistory > 1866)
        #expect(withMatches > 8)
    }
}

struct ProgressTests {
    @Test func frequencyReviewUsesTheWholeBandAndSharesSchedules() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let user = try UserStore(url: url)
        let db = try SQLiteDictionary()
        let bands = try await db.characterBands()
        let first = try #require(bands.first)
        let large = try #require(bands.first { $0.lowerRank == 500 })
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = try await db.characters(in: large, offset: 0, limit: large.count)
        let ids = entries.map(\.id)
        #expect(ids.count == 501)
        let shared = try #require(await db.detail(ids[490]))
        let list = try await user.createList("Shared", entries: [shared.entry.id])
        let existing = try await user.prepareReview(in: .savedList(list), details: [shared],
                                                    at: now.addingTimeInterval(-60))
        let card = try #require(existing.first)
        let start = try await user.prepareReview(in: large, dictionary: db, at: now)
        #expect(start.map(\.entry) == Array(ids.prefix(30)))
        #expect(try await user.entriesMissingCards(in: .entries(ids)).isEmpty)
        #expect(try await user.counts(at: now).new == 501)
        let next = try await user.review(card, grade: .good, at: now)
        let reopened = try UserStore(url: url)
        let due = try await reopened.prepareReview(in: large, dictionary: db, at: next)
        #expect(due.first?.id == card.id)
        #expect(due.first?.repetitions == 1)
        #expect(due.dropFirst().map(\.entry) == Array(ids.prefix(29)))
        let other = try await reopened.prepareReview(in: first, dictionary: db, at: next)
        #expect(other.first?.entry == "U+6211")
        #expect(Set(other.map(\.entry)).isDisjoint(with: ids))
        #expect(try await reopened.lists().filter { $0.id != SavedList.favorites }.map(\.id) == [list])
    }

    @Test func everyFrequencyBandHasPlayableCardsAndOmitsEmptyAnswers() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let user = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        let db = try SQLiteDictionary()
        let bands = try await db.characterBands()
        for band in bands {
            let rows = try await db.characters(in: band, offset: 0, limit: band.count)
            let queue = try await user.prepareReview(in: band, dictionary: db)
            let missing = Set(try await user.entriesMissingCards(in: .entries(rows.map(\.id))))
            #expect(!queue.isEmpty)
            let expected = rows.map(\.id).filter { !missing.contains($0) }
            #expect(queue.map(\.entry) == Array(expected.prefix(30)))
            for id in missing {
                let detail = try #require(await db.detail(id))
                #expect(StudyAnswer(for: detail).isEmpty)
            }
        }
    }

    @Test func exampleListsKeepWholeSentencesSeparateFromTheirHanziAndSupportStudy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let user = try UserStore(url: url)
        let db = try SQLiteDictionary()
        let particle = try #require(await db.search("地", scope: .words).first { $0.glyph == "地" && $0.preview == "de" })
        let example = try #require(await db.detail(particle.id)?.examples.first)
        #expect(example.text == "小雨轻轻地下。")
        #expect(example.units.map(\.pinyin) == ["xiǎo", "yǔ", "qīng", "qīng", "de", "xià", ""])
        #expect(example.units.last?.characterID == nil)
        #expect(example.units.filter(\.highlighted).map(\.id) == [4])
        let chars = Array(example.units.compactMap(\.characterID).prefix(4))
        let id = try await user.createList("Sentences", entries: [example.id])
        try await user.setMembership(id, entries: chars, included: true)
        #expect(try await user.sharedMemberships(for: chars).contains(id))
        #expect(try await user.entries(in: id).count == 4)
        try await user.setMembership(id, entries: chars, included: false)
        let saved = try await user.listArchive(id).encoded()
        let reopened = try UserStore(url: url)
        let copy = try await reopened.importList(saved, dictionary: db)
        let ids = try await reopened.entries(in: copy)
        #expect(ids == [example.id])
        let row = try #require(await db.summaries(ids).first)
        #expect(row.kind == .sentence)
        let detail = try #require(await db.detail(row.id))
        #expect(detail.examples.first?.text == example.text)
        let answer = StudyAnswer(for: detail)
        #expect(answer.meaning == example.translation)
        #expect(answer.mandarin == "xiǎo yǔ qīng qīng de xià")
        let queue = try await reopened.prepareReview(in: .savedList(copy), details: [detail])
        #expect(queue.map(\.entry) == [example.id])
    }

    @Test func grammarGroupsFilterMembershipAndShareTheOriginalFSRSSchedule() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let user = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        let db = try SQLiteDictionary()
        try await user.installParticleList(dictionary: db)
        let list = try #require(await user.lists().first { $0.usesCharacterGrid })
        let ids = try await user.entries(in: list.id)
        let sections = try await db.grammarSections(for: db.summaries(ids))
        #expect(sections.count == 16)
        #expect(sections.flatMap(\.entries).map(\.id) == ids)
        let first = try #require(sections.first)
        #expect(first.entries.count == 30)
        let selected = first.entries.map(\.id)
        let scope = StudyScope.entries(selected)
        var details = [EntryDetail]()
        for id in selected {
            let detail = try #require(await db.detail(id))
            #expect(detail.examples.count == 4)
            #expect(detail.sources.contains { $0.id == "hg-practice" })
            details.append(detail)
        }
        let now = Date(timeIntervalSince1970: 1800000000)
        let queue = try await user.prepareReview(in: scope, details: details, at: now)
        #expect(Set(queue.map(\.entry)) == Set(selected))
        let card = try #require(queue.first)
        try await user.review(card, grade: .good, at: now)
        let other = StudyScope.entries(sections[1].entries.map(\.id))
        #expect(try await user.prepareReview(in: other, details: [], at: now).isEmpty)
        let full = try await user.prepareReview(in: .savedList(list.id), details: [], at: now)
        #expect(full.count == 29)
        #expect(!full.contains { $0.entry == card.entry })
        let changed = try await db.grammarSections(for: db.summaries(Array(selected.dropFirst()) + ["U+5C71"]))
        #expect(changed.map(\.title) == [first.title, "Other"])
        #expect(changed[0].entries.count == 29)
        #expect(changed[1].entries.map(\.glyph) == ["山"])
    }

    @Test func particleListInstallsOnceAndRespectsUserDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let store = try UserStore(url: url)
        let db = try SQLiteDictionary()
        #expect(try await store.installParticleList(dictionary: db))
        let reopened = try UserStore(url: url)
        #expect(try await !reopened.installParticleList(dictionary: db))
        let list = try #require(await reopened.lists().first { $0.name == "Grammatical Particles" })
        let members = try await reopened.entries(in: list.id)
        let entries = try await db.summaries(members)
        #expect(list.usesCharacterGrid)
        #expect(entries.count == 1174)
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(Set(entries.filter { $0.glyph == "得" }.map(\.preview)) == ["de", "dé", "děi"])
        #expect(Set(["们", "被", "把", "吗", "不", "和", "如果", "应该", "能", "个", "起来"])
            .isSubset(of: entries.map(\.glyph)))
        #expect(entries.prefix(6).map(\.preview) == ["de", "de", "de", "le", "zhe", "guo"])
        #expect(Set(try await db.dailyWords().map(\.glyph)).isDisjoint(with: entries.map(\.glyph)))
        #expect(try await reopened.queue().isEmpty)
        try await reopened.deleteList(list.id)
        #expect(try await !reopened.installParticleList(dictionary: db))
        #expect(try await reopened.lists().count == 1)
    }

    @Test func grammarUpdatePreservesListIdentityEditsAndActiveCards() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let db = try SQLiteDictionary()
        let store = try UserStore(url: url)
        try await store.installParticleList(dictionary: db)
        let initial = try #require(await store.lists().first { $0.usesCharacterGrid })
        let complete = try await store.entries(in: initial.id)
        let detail = try #require(await db.detail(complete[0]))
        try await store.addCard(for: detail)
        let review = try #require(await store.queue().first)
        try await store.review(review, grade: .good)

        // Recreate the first release's 30-entry list and one-column installation marker.
        var sqlite: OpaquePointer?
        #expect(sqlite3_open(url.path, &sqlite) == SQLITE_OK)
        let status = sqlite3_exec(sqlite, """
            DELETE FROM list_entry WHERE entry NOT IN (SELECT entry FROM list_entry ORDER BY added DESC LIMIT 30);
            DROP TABLE installed_list;
            CREATE TABLE installed_list(resource TEXT PRIMARY KEY);
            INSERT INTO installed_list VALUES('Grammatical Particles');
            PRAGMA user_version=4;
            """, nil, nil, nil)
        sqlite3_close(sqlite)
        #expect(status == SQLITE_OK)
        #expect(try await store.entries(in: initial.id) == Array(complete.prefix(30)))
        try await store.setMembership(initial.id, entry: complete[1], included: false)
        try await store.setMembership(initial.id, entry: "U+5C71", included: true)
        try await store.setMembership(initial.id, entry: complete[31], included: true)
        let existing = try await store.entries(in: initial.id)
        let upgraded = try UserStore(url: url)
        #expect(try await upgraded.installParticleList(dictionary: db))
        let updatedIDs = try await upgraded.entries(in: initial.id)
        #expect(updatedIDs == existing + complete.dropFirst(30).filter { !existing.contains($0) })
        #expect(try await upgraded.reviewCount() == 1)
        #expect(try await upgraded.lists().filter(\.usesCharacterGrid).map(\.id) == [initial.id])
        try await upgraded.renameList(initial.id, to: "Grammar")
        #expect(try await upgraded.lists().first(where: { $0.id == initial.id })?.usesCharacterGrid == true)
        #expect(try await !upgraded.installParticleList(dictionary: db))
    }

    @Test func listReviewsShareSchedulingAndFollowCurrentMembership() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let start = Date(timeIntervalSince1970: 1_773_000_000)
        let dictionary = try SQLiteDictionary()
        let character = try #require(await dictionary.detail("U+570B"))
        let wordSummary = try #require(await dictionary.search("zhong1 guo2", scope: .words).first)
        let word = try #require(await dictionary.detail(wordSummary.id))
        let outside = try #require(await dictionary.detail("U+5C71"))

        let user = try UserStore(url: url)
        let list = try #require(await user.createList("Review", at: start))
        let other = try #require(await user.createList("Other", at: start))
        try await user.setMembership(list, entry: character.entry.id, included: true, at: start)
        try await user.setMembership(list, entry: word.entry.id, included: true, at: start)
        try await user.setMembership(other, entry: character.entry.id, included: true, at: start)

        try await user.addCard(for: outside, at: start)
        #expect(Set(try await user.entriesMissingCards(in: .savedList(list))) == [character.entry.id, word.entry.id])
        let details = [character, word, outside]
        let cards = try await user.prepareReview(in: .savedList(list), details: details, at: start)
        #expect(Set(cards.map(\.entry)) == [character.entry.id, word.entry.id])
        #expect(cards.count == 2)
        #expect(try await user.counts(at: start).new == 3)
        #expect(try await user.entriesMissingCards(in: .savedList(list)).isEmpty)

        let card = try #require(cards.first { $0.entry == character.entry.id })
        let due = try await user.review(card, grade: .good, at: start)
        try await user.setMembership(list, entry: word.entry.id, included: false, at: start)
        #expect(try await user.prepareReview(in: .savedList(list), details: details, at: start).isEmpty)
        #expect(try await user.prepareReview(in: .savedList(other), details: [character], at: start).isEmpty)
        #expect(Set(try await user.queue(at: start).map(\.entry)) == [word.entry.id, outside.entry.id])

        try await user.deleteList(list)
        let reopened = try UserStore(url: url)
        #expect(try await reopened.prepareReview(in: .savedList(list), details: details, at: due).isEmpty)
        #expect(try await reopened.reviewCount() == 1)
        let resumed = try await reopened.prepareReview(in: .savedList(other), details: [], at: due)
        #expect(resumed.map(\.id) == [card.id])
        #expect(resumed.map(\.repetitions) == [1])
        #expect(try await reopened.queue(at: due).filter { $0.entry == word.entry.id }.count == 1)
    }

    @Test func reviewedEntryHasNoSecondCardBeforeItsNextReview() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date(timeIntervalSince1970: 1_773_000_000)
        let dictionary = try SQLiteDictionary()
        let entry = try #require(await dictionary.detail("U+570B"))
        let user = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        try await user.addCard(for: entry, at: start)
        let card = try #require(await user.queue(at: start).first)
        let due = try await user.review(card, grade: .easy, at: start)
        let list = try #require(await user.createList("Review", at: start))
        try await user.setMembership(list, entry: entry.entry.id, included: true, at: start)
        let beforeDue = due.addingTimeInterval(-1)
        #expect(try await user.prepareReview(in: .savedList(list), details: [entry], at: beforeDue).isEmpty)
        let next = try await user.prepareReview(in: .savedList(list), details: [], at: due)
        #expect(next.map(\.id) == [card.id])
        #expect(next.map(\.repetitions) == [1])
    }

    @Test func bundledJoyoListCanEnrollAndReviewItsEntireRepertoire() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let start = Date(timeIntervalSince1970: 1_773_000_000)
        let dictionary = try SQLiteDictionary()
        let entries = try await dictionary.joyoMandarinEntries()
        let ids = entries.map(\.id)
        let scope = StudyScope.entries(ids)
        let user = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        let outside = try #require(await dictionary.detail("U+4F60"))
        try await user.addCard(for: outside, at: start.addingTimeInterval(-1))
        #expect(try await user.queue(at: start).first?.entry == outside.entry.id)
        let missing = try await user.entriesMissingCards(in: scope)
        #expect(Set(missing) == Set(ids))
        var details: [EntryDetail] = []
        for id in missing {
            details.append(try #require(await dictionary.detail(id)))
        }
        let cards = try await user.prepareReview(in: scope, details: details, at: start)
        #expect(cards.count == 30)
        #expect(Set(cards.map(\.entry)).isSubset(of: Set(ids)))
        #expect(Set(cards.map(\.entry)).count == 30)
        #expect(try await user.entriesMissingCards(in: scope).isEmpty)
        let card = try #require(cards.first)
        try await user.review(card, grade: .good, at: start)
        let nextQueue = try await user.prepareReview(in: scope, details: [], at: start)
        #expect(nextQueue.count == 30)
        #expect(!nextQueue.contains { $0.entry == card.entry })
    }

    @Test func listFilesPreserveMixedEntryOrderAndImportAsIndependentLists() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let dictionary = try SQLiteDictionary()
        let word = try #require(await dictionary.search("zhong1 guo2", scope: .words).first { $0.glyph == "中国" })
        let source = try UserStore(url: directory.appendingPathComponent("Source.sqlite"))
        let date = Date(timeIntervalSince1970: 1_773_000_000)
        let name = "漢字 / Vocabulary"
        let original = try #require(await source.createList(name, at: date))
        let entries = ["U+56FD", word.id, "U+570B"]
        for (offset, id) in entries.reversed().enumerated() {
            try await source.setMembership(original, entry: id, included: true,
                                           at: date.addingTimeInterval(Double(offset)))
        }
        try await source.setNote("Private note", for: "U+56FD")
        let archive = try await source.listArchive(original)
        #expect(archive.entries == entries)

        let url = directory.appendingPathComponent("Destination.sqlite")
        let destination = try UserStore(url: url)
        let existing = try #require(await destination.createList(name, at: date))
        try await destination.setMembership(existing, entry: "U+4E2D", included: true)
        let imported = try await destination.importList(archive.encoded(), dictionary: dictionary, at: date)
        #expect(imported != existing)
        #expect(try await destination.entries(in: existing) == ["U+4E2D"])
        #expect(try await destination.notes().isEmpty)
        #expect(try await destination.counts().new == 0)
        let empty = try await source.listArchive(SavedList.favorites)
        let emptyID = try await destination.importList(empty.encoded(), dictionary: dictionary, at: date)
        #expect(emptyID != SavedList.favorites)

        let reopened = try UserStore(url: url)
        #expect(try await reopened.listArchive(imported).name == name)
        #expect(try await reopened.entries(in: imported) == entries)
        #expect(try await reopened.listArchive(emptyID).name == "Favorites")
        #expect(try await reopened.entries(in: emptyID).isEmpty)
        var details: [EntryDetail] = []
        for id in entries { details.append(try #require(await dictionary.detail(id))) }
        let review = try await reopened.prepareReview(in: .savedList(imported), details: details)
        #expect(Set(review.map(\.entry)) == Set(entries))
    }

    @Test func invalidListFilesLeaveExistingListsIntact() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let dictionary = try SQLiteDictionary()
        let store = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        let before = try await store.lists()
        for file in [
            "{",
            #"{"version":2,"name":"Future","entries":[]}"#,
            #"{"version":1,"name":" ","entries":[]}"#,
            #"{"version":1,"name":"Missing entry","entries":["U+56FD","U+FFFF"]}"#,
        ] {
            await #expect(throws: StorageError.self) { try await store.importList(Data(file.utf8), dictionary: dictionary) }
            #expect(try await store.lists() == before)
        }

        let duplicate = SavedListArchive(name: "Deduplicated", entries: ["U+56FD", "U+4E2D", "U+56FD"])
        let imported = try await store.importList(duplicate.encoded(), dictionary: dictionary)
        #expect(try await store.entries(in: imported) == ["U+56FD", "U+4E2D"])
    }

    @Test func cardsPersistAfterRestartAndBackupRoundTrip() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let time = Date(timeIntervalSince1970: 1_773_000_000)
        let db = try SQLiteDictionary()
        let entry = try #require(await db.detail("U+570B"))
        let progress = try UserStore(url: url)
        #expect(try await progress.addCard(for: entry, at: time))
        #expect(try await !progress.addCard(for: entry, at: time))
        #expect(try await progress.counts(at: time).new == 1)
        let queue = try await progress.queue(at: time)
        #expect(queue.count == 1)
        let card = try #require(queue.first)
        #expect(StudyAnswer(for: entry).mandarin == "guó")
        #expect(StudyAnswer(for: entry).meaning == "nation, country, nation-state")
        let next = try await progress.review(card, grade: .good, at: time)
        #expect(next > time)
        await #expect(throws: StorageError.self) { try await progress.review(card, grade: .easy, at: time) }
        let listID = try #require(await progress.createList("  漢字  ", at: time))
        try await progress.setMembership(listID, entry: entry.entry.id, included: true)
        try await progress.setMembership(SavedList.favorites, entry: entry.entry.id, included: true)
        try await progress.setKnownJapanese("U+56FD", known: true)
        try await progress.setNote("My note", for: entry.entry.id)

        let reopened = try UserStore(url: url)
        #expect(try await reopened.reviewCount() == 1)
        #expect(try await reopened.counts(at: time).new == 0)
        #expect(try await reopened.knowsJapanese("U+56FD"))
        #expect(try await reopened.note(for: entry.entry.id) == "My note")
        #expect(try await reopened.memberships(for: entry.entry.id) == [listID, SavedList.favorites])
        let backup = try await reopened.exportProgress()
        let restored = try UserStore(url: directory.appendingPathComponent("Restored.sqlite"))
        try await restored.importProgress(backup)
        #expect(try await restored.reviewCount() == 1)
        #expect(try await restored.entries(in: listID) == [entry.entry.id])
        #expect(try await restored.queue(at: next).map(\.id) == [card.id])

        var invalid = try #require(JSONSerialization.jsonObject(with: backup) as? [String: Any])
        var tables = try #require(invalid["tables"] as? [String: Any])
        tables["review"] = []
        invalid["tables"] = tables
        let malformed = try JSONSerialization.data(withJSONObject: invalid)
        await #expect(throws: StorageError.self) { try await restored.importProgress(malformed) }
        #expect(try await restored.reviewCount() == 1)
    }

    @Test(arguments: ["2026-03-08T01:55:00-05:00", "2026-11-01T01:55:00-04:00"])
    func shortTermReviewUsesElapsedTimeAcrossDST(instant: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let time = try #require(ISO8601DateFormatter().date(from: instant))
        let dictionary = try SQLiteDictionary()
        let detail = try #require(await dictionary.detail("U+570B"))
        let progress = try UserStore(url: directory.appendingPathComponent("Progress.sqlite"))
        try await progress.addCard(for: detail, at: time)
        let card = try #require(await progress.queue(at: time).first)
        let due = try await progress.review(card, grade: .good, at: time)

        #expect(due.timeIntervalSince(time) == 600)
        #expect(try await progress.queue(at: due.addingTimeInterval(-1)).isEmpty)
        #expect(try await progress.queue(at: due).first?.repetitions == 1)
    }

    @Test func migratesPreviousDatabase() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let original = try UserStore(url: url)
        try await original.setNote("Existing note", for: "U+570B")
        var sqlite: OpaquePointer?
        #expect(sqlite3_open(url.path, &sqlite) == SQLITE_OK)
        let status = sqlite3_exec(sqlite, """
            DROP INDEX card_active_entry;
            DROP INDEX card_due;
            ALTER TABLE card DROP COLUMN active;
            ALTER TABLE card DROP COLUMN buried_until;
            DROP TABLE installed_list;
            PRAGMA user_version=1;
            """, nil, nil, nil)
        sqlite3_close(sqlite)
        #expect(status == SQLITE_OK)
        let migrated = try UserStore(url: url)
        #expect(try await migrated.note(for: "U+570B") == "Existing note")
        #expect(try await migrated.queue().isEmpty)
    }

    @Test func legacyCardsKeepTheirReviewLogsAndShareOneSchedule() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Progress.sqlite")
        let start = Date(timeIntervalSince1970: 1_773_000_000)
        let dictionary = try SQLiteDictionary()
        let detail = try #require(await dictionary.detail("U+570B"))
        let original = try UserStore(url: url)
        try await original.addCard(for: detail, at: start)
        let initial = try #require(await original.queue(at: start).first)
        let due = try await original.review(initial, grade: .good, at: start)

        var sqlite: OpaquePointer?
        #expect(sqlite3_open(url.path, &sqlite) == SQLITE_OK)
        let status = sqlite3_exec(sqlite, """
            DROP INDEX card_active_entry;
            DROP INDEX card_due;
            ALTER TABLE card DROP COLUMN active;
            CREATE INDEX card_due ON card(due, buried_until);
            UPDATE card SET id=entry||'/reading',family='reading',buried_until=due+14400;
            UPDATE review SET card=replace(card,'/combined','/reading');
            INSERT INTO card SELECT entry||'/meaning',entry,'meaning',due,reps,state,buried_until FROM card;
            INSERT INTO review SELECT replace(card,'/reading','/meaning'),rep,reviewed,rating,algorithm,parameters,log FROM review;
            DROP TABLE installed_list;
            PRAGMA user_version=2;
            """, nil, nil, nil)
        sqlite3_close(sqlite)
        #expect(status == SQLITE_OK)

        let migrated = try UserStore(url: url)
        let active = try await migrated.queue(at: due)
        #expect(active.map(\.id) == ["U+570B/meaning"])
        #expect(active.map(\.due) == [due])
        #expect(active.map(\.repetitions) == [1])
        #expect(try await migrated.reviewCount() == 2)
        #expect(try await !migrated.addCard(for: detail, at: start))

        let backup = try await migrated.exportProgress()
        var legacy = try #require(JSONSerialization.jsonObject(with: backup) as? [String: Any])
        var tables = try #require(legacy["tables"] as? [String: Any])
        let cards = try #require(tables["card"] as? [[Any]])
        for version in 1...2 {
            tables["card"] = cards.map { Array($0.prefix(5 + version)) }
            legacy["tables"] = tables
            legacy["version"] = version
            let restored = try UserStore(url: directory.appendingPathComponent("Restored\(version).sqlite"))
            try await restored.importProgress(JSONSerialization.data(withJSONObject: legacy))
            let current = try #require(await restored.queue(at: due).first)
            #expect(current.id == active.first?.id)
            #expect(try await restored.counts(at: due).due == 1)
            #expect(try await restored.reviewCount() == 2)
            _ = try await restored.review(current, grade: .good, at: due)
            #expect(try await restored.reviewCount() == 3)
        }
    }
}
