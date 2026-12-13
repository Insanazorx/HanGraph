import importlib.util
import json
from pathlib import Path
import sqlite3
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("ingest", ROOT / "Scripts/ingest/build_dictionary.py")
ingest = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ingest)


class DictionaryIntegrity(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect((ROOT / "Resources/Dictionary.sqlite").as_uri() + "?mode=ro", uri=True)

    def tearDown(self):
        self.db.close()

    def test_immutable_inputs_and_integrity(self):
        self.assertTrue(ingest.verified(ingest.SNAPSHOTS / "Unihan-17.0.0.zip", ingest.UNIHAN_HASH))
        self.assertTrue(ingest.verified(ingest.SNAPSHOTS / "CC-CEDICT.gz", ingest.CEDICT_HASH))
        self.assertEqual(self.db.execute("PRAGMA quick_check").fetchall(), [("ok",)])
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(self.db.execute("SELECT count(*) FROM entry").fetchone(),
                         self.db.execute("SELECT count(*) FROM lookup").fetchone())

    def test_frequency_uses_pinned_subtitle_counts_for_every_character(self):
        path = ingest.verified(ingest.SNAPSHOTS / "SUBTLEX-CH-CHR", ingest.SUBTLEX_HASH)
        counts = ingest.subtitle_counts(path)
        rows = self.db.execute("""SELECT priority, glyph, occurrences, frequency.source FROM entry
            JOIN character_frequency AS frequency ON frequency.entry=id
            WHERE kind='character' ORDER BY priority""").fetchall()
        codes = [ord(glyph) for _, glyph, _, _ in rows]
        self.assertEqual(len(rows), self.db.execute("SELECT count(*) FROM entry WHERE kind='character'").fetchone()[0])
        self.assertTrue(counts.keys() <= set(codes))
        self.assertEqual(codes, sorted(codes, key=lambda code: (-counts.get(code, 0), code)))
        self.assertEqual([row[0] for row in rows], list(range(1, len(rows) + 1)))
        self.assertTrue(all(count == counts.get(ord(glyph), 0) and source == "subtlex-ch"
                            for _, glyph, count, source in rows))

    def test_bundled_readings_exclude_kun_yomi(self):
        self.assertEqual(self.db.execute("""SELECT count(*) FROM reading
            WHERE system LIKE 'kun%' OR property='kJapaneseKun'""").fetchone()[0], 0)

    def test_grammar_file_matches_reviewed_readings_and_stays_out_of_notifications(self):
        archive, spellings = ingest.grammar_list(self.db)
        path = ROOT / "Resources/Grammatical Particles.json"
        self.assertEqual(archive, json.loads(path.read_text(encoding="utf-8")))
        self.assertEqual(len(archive["entries"]), 1174)
        daily = {g for g, in self.db.execute("SELECT glyph FROM entry e JOIN daily_word d ON d.entry=e.id")}
        self.assertFalse(daily & spellings)

    def test_grammar_examples_are_complete_and_every_hanzi_opens(self):
        examples, codes = ingest.practice_sentences()
        self.assertEqual(len(examples), 1174)
        glyphs = set(self.db.execute("SELECT id,glyph FROM entry WHERE kind='character'"))
        self.assertTrue(all((ingest.char_id(code), chr(code)) in glyphs for code in codes))
        stored = self.db.execute("""SELECT e.glyph,r.value,x.ordinal,s.sentence FROM grammar_entry g
            JOIN entry e ON e.id=g.entry JOIN reading r ON r.entry=e.id AND r.system='mandarin'
            JOIN entry_example x ON x.entry=e.id JOIN example_sentence s ON s.id=x.example
            WHERE s.source='hg-practice' ORDER BY g.ordinal,x.ordinal""")
        self.assertEqual(stored.fetchall(), [(g, p, i, text) for (g,p),lines in examples.items()
                                              for i,text in enumerate(lines,1)])
        self.assertEqual(self.db.execute("SELECT count(DISTINCT category) FROM grammar_entry").fetchone(), (16,))

    def test_phonetics_and_daily_words_are_sourced(self):
        ingest.verified(ingest.SNAPSHOTS / "MakeMeAHanzi-dictionary.txt", ingest.PHONETIC_HASH)
        ingest.verified(ingest.SNAPSHOTS / "SUBTLEX-CH-WF_PoS", ingest.WORD_POS_HASH)
        self.assertEqual(self.db.execute("""SELECT count(*),count(DISTINCT component)
            FROM phonetic_component WHERE source='mmh'""").fetchone(), (5029, 1362))
        self.assertEqual(self.db.execute("""SELECT count(*) FROM daily_word d JOIN entry e ON e.id=d.entry
            WHERE d.source='subtlex-pos' AND d.occurrences>=700 AND e.kind='word'
              AND d.pos IN ('n','v','a','vn','an','ad','t') AND e.gloss NOT LIKE '%particle%'""").fetchone(), (1000,))
        self.assertEqual(self.db.execute("""SELECT count(*) FROM entry WHERE kind='word'
            AND preview GLOB '*[a-zA-Z][1-5]*'""").fetchone(), (0,))
        self.assertEqual(self.db.execute("""SELECT count(*) FROM reading WHERE system='mandarin'
            AND value LIKE '%xx5%'""").fetchone(), (0,))
        self.assertEqual(ingest.display_pinyin("Zhong1 guo2 nu:3 er2 peng2 you5"), "Zhōng guó nǚ ér péng you")

    def test_sentence_alignment_and_attribution(self):
        hanzi = {g for g, in self.db.execute("SELECT glyph FROM entry WHERE kind='character'")}
        rows = self.db.execute("""SELECT sentence,pinyin,english,source,chinese_id,chinese_author,
            english_id,english_author FROM example_sentence""")
        for sentence, pinyin, english, source, *credits in rows:
            self.assertRegex(english, "[A-Za-z]")
            self.assertTrue(all(c in hanzi or c in "。，！？、：《》“”" for c in sentence))
            self.assertEqual(sum(c in hanzi for c in sentence), len(pinyin.split()))
            self.assertEqual(all(credits), source == "tatoeba")
        for text, pinyin, offset, word, reading in self.db.execute("""
                SELECT s.sentence,s.pinyin,x.start,e.glyph,e.preview FROM entry_example x
                JOIN entry e ON e.id=x.entry JOIN example_sentence s ON s.id=x.example"""):
            self.assertEqual(text[offset:offset + len(word)], word)
            start = sum(c in hanzi for c in text[:offset])
            self.assertEqual(" ".join(pinyin.split()[start:start + len(word)]), reading.lower())
        self.assertEqual(self.db.execute("""SELECT count(*) FROM (
            SELECT d.entry FROM daily_word d LEFT JOIN entry_example x ON d.entry=x.entry
            GROUP BY d.entry HAVING count(DISTINCT x.example)>=2)""").fetchone(), (1000,))

    def test_tone_and_script_keys_preserve_original(self):
        self.assertEqual(ingest.numbered("lǜ"), "lü4")
        self.assertEqual(ingest.pinyin_marks("lü4"), "lǜ")
        self.assertEqual(ingest.fold("quốc"), "quoc")
        candidates = self.db.execute("""SELECT r.value FROM exact x
            JOIN entry e ON x.entry=e.search_id
            JOIN reading r ON r.entry=e.id
            WHERE x.key=? AND e.id=? AND r.system='korean'""", ("국", "U+570B")).fetchall()
        self.assertEqual(candidates, [("국",)])

    def test_only_curated_historical_pairs_expose_edges(self):
        positive = self.db.execute("""SELECT count(*) FROM pattern_example
            WHERE contrast=0 AND historical_value LIKE '%k'""").fetchone()[0]
        self.assertEqual(positive, 14)
        dental = self.db.execute("""SELECT count(*) FROM pattern_example
            WHERE contrast=0 AND historical_value LIKE '%t'""").fetchone()[0]
        self.assertEqual(dental, 9)
        self.assertEqual(self.db.execute("""SELECT count(*) FROM pattern_example
            WHERE entry='U+56FD'""").fetchone()[0], 0)


if __name__ == "__main__":
    unittest.main()
