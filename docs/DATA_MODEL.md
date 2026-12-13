# Data model

The read-only dictionary ships as `Resources/Dictionary.sqlite`. `entry` has stable Unicode codepoint IDs for characters and a hash of original traditional form, simplified form and Pinyin for words. Its integer key is local to the generated database and backs the full-text index. `form`, `reading`, `variant` and `historical` retain source IDs. The Japanese fields contain on’yomi in kana or romaji. `compound` indexes words by the written characters they contain. `pattern_example` requires exact foreign keys to both a historical record and a modern reading.

Search evaluates exact forms and reading keys first, then FTS5 prefix relevance. Normalized keys live in the index. Raw character identity is byte-sensitive and word glosses remain sourced in English. Character results use Mandarin corpus rank to break relevance ties. The `character_frequency` table stores each glyph’s observed SUBTLEX-CH count and source. Character `entry.priority` stores its one-based rank, ordered by count descending and then by Unicode scalar. The index covers all bundled characters, including the zero-count tail. Rank navigation opens contiguous bands through indexed range queries.

Pinyin Chart builds one in-memory syllable and tone index on first use from the bundled character readings. Each hit references a character position in corpus order. The chart applies a union of selected collection memberships to those positions. A polyphonic character can occur under each sourced reading and tone. Overlapping collections count a character once, and saved words are excluded from the character scope. The last selection is stored as collection identifiers. Zero-initial spellings, shortened finals and umlaut aliases normalize to the same keys as their full finals. [Spelling rules in Pinyin](https://www.polyu.edu.hk/bepth/introduction-to-phonetics/spelling-rules-in-pinyin/?sc_lang=en)

The Characters section in a Hanzi word’s detail traverses the displayed headword in order and resolves each scalar to its exact character entry. The section preserves repetitions and shows any character without a bundled entry as unavailable.

The writable SQLite database is in Application Support under `HanGraph/Progress.sqlite`. Bookmarks, custom lists, list membership, notes, history, and known Japanese glyphs are independent of study cards. Each enrolled entry has one active FSRS card. The answer includes the Mandarin reading and meaning when available. Grading commits the new state, algorithm version, full parameters and review log in one transaction. Due dates and reviews are absolute timestamps. A due-time and repetition check rejects stale grades.

Saving a dictionary entry adds its list membership. Opening a review from a saved list or Jōyō × Mandarin creates missing cards from available dictionary data. The queue filters by list membership or the bundled repertoire and selects up to 30 eligible cards. Deleting a list or removing an entry preserves existing card state and review history.

Frequency review uses a temporary list of IDs from the full inclusive rank interval, independent of grid pagination. Entries with neither a Mandarin reading nor a definition cannot produce an answer and are skipped. The user database creates only missing FSRS cards. Due reviews retain chronological priority, followed by unseen cards in Mandarin frequency order. Sessions use the standard 30-card limit. The review shares card state across lists and adds no rows to the Lists menu.

When upgrading separate Mandarin and meaning cards, the app continues an existing FSRS state for each entry. It prefers a reviewed card, then the earlier due date, then the higher repetition count. Both original cards and review logs are retained. The selected card supplies the schedule for the combined answer, and any previous sibling deferral no longer applies.

## Progress backup

**Export Progress** produces a JSON object with integer `version` and a `tables` object. Each table contains ordered rows of tagged SQLite values (`text`, `integer`, `real`, `null`). Associated values use Swift Codable’s `_0` key. Column order is the order in [UserStore.swift](../Data/SQLite/UserStore.swift)’s migrations. Version 2 appends `buried_until` to the card row. Version 3 appends `active` and migrates older backups to one active card per entry. The import action replaces the selected user database in a transaction after the user confirms. It validates known tables, column counts, JSON scheduler state, referential integrity and review counts before committing.

## List files

**Export List** writes a UTF-8 JSON object with `version` (`1`), `name` and `entries` (stable dictionary IDs in display order). For example, `{"version":1,"name":"Hanzi","entries":["U+4E2D","U+56FD"]}`. The export includes list membership and order only. **Import List** adds a new study list in a single transaction. It keeps the first occurrence of each entry and requires all referenced IDs to exist in the bundled dictionary. Importing a file from Favorites or Jōyō × Mandarin creates a regular study list.

[Grammatical Particles](../Resources/Grammatical%20Particles.json) contains 1,174 CC-CEDICT entry IDs spanning 1,149 spellings. The first 30 are the original particle readings. The build resolves each [reviewed selection](../Scripts/ingest/grammar.tsv) by traditional spelling, simplified spelling and numbered Pinyin. A spelling may have multiple grammatical readings. Entries retain every dictionary sense, including lexical uses. The selection covers grammatical morphemes, function words and multiword constructions in the pinned dictionary, with selected literary markers. It is an editorial study list with open boundaries.

User schema 5 stores the installed revision and list ID in `installed_list`. The first upgrade from schema 4 identifies the old named list by its original entries. It appends missing additions in one transaction, preserving the order of existing entries, personal additions, removed original entries and review history. Installation markers survive deletion. Progress backups retain version 3 and include the ordinary list rows. Exported list files retain version 1.

## Grammar groups and practice sentences

Dictionary schema 5 indexes the 16 study groups in `grammar_entry`, keyed by the original lexical entry ID. The app intersects the ordered group inventory with current list membership. Personal additions without a classification appear in Other. Group review passes only these IDs to the existing FSRS queue and shares active cards, due dates and logs with full-list review. Progress schema 5 and portable list version 1 are unchanged.

The importer joins [practice examples](../Scripts/ingest/grammar-examples.tsv) to the selected readings by exact simplified spelling and numbered Mandarin Pinyin. It validates four distinct sentences per reading, the target spelling in every sentence and the presence of Unihan records for every Hanzi. The `example_sentence` table stores a sentence once, with space-separated Mandarin syllables, English translation and source identifiers. Punctuation consumes no syllable. The `entry_example` table stores the selected reading's entry ID, display order, sentence ID and zero-based Unicode scalar offset. The importer checks both spelling and aligned reading at that offset. Character links use the exact Unicode scalar at each position, including repeated characters. All additional characters enter the ordinary frequency bands under the same ranking rules.

## Dictionary projections

Word IDs and search retain the original numbered CC-CEDICT Pinyin. Display text uses tone marks, including Mandarin readings embedded in glosses. Neutral syllables carry no tone mark. The `japanese_form` table follows each simplified form to its traditional variants, then to attested Japanese new forms. When no new form is listed, the original needs Jōyō membership or both a JIS X 0208 entry and a Japanese reading. Separate originals and multiple Japanese targets are preserved.

The `phonetic_component` table records explicit `pictophonetic` assignments with a phonetic component in Make Me a Hanzi. Members follow Mandarin frequency rank. A shared component does not guarantee identical modern readings.

## Daily word

The importer ranks two-to-four-character SUBTLEX-CH words with a primary tag of n, v, a, vn, an, ad or t and at least 700 occurrences. It excludes every spelling in the grammar list, words with any u or y tag, particle glosses and ambiguous eligible dictionary matches. The first 1,000 eligible spellings supply the daily rotation. The title contains the word and its Mandarin Pinyin. The body uses the first English sense.

The app registers a recurring local notification at 09:00 for each valid day of the month. It refreshes each slot for its next calendar date when the app becomes active. If the app stays closed for a month or longer, a slot can repeat its previous word. Opening a notification resolves the exact dictionary ID. Turning off Daily Word removes only those requests.

## Sentence lists

Each sentence has a stable `ex:` ID made from the first 24 hexadecimal characters of the SHA-256 digest of its UTF-8 text. Reordering, Pinyin corrections and translation updates leave its identity unchanged. The dictionary resolves these IDs for details and lists separately from search and word rankings. Existing list, progress and FSRS tables accept these IDs. Import into earlier dictionaries without the example will fail the normal availability check. Save the entire sentence for a combined Pinyin and meaning card or select Hanzi to save their existing Unicode IDs. Multiple entries are inserted atomically in occurrence order.

## Updating the example snapshot

Regular offline builds use the checked TSV alone. For a new candidate set, start from an existing bundled dictionary, Python 3.9, Jieba 0.42.1 and pypinyin 0.55.0. Place the original `cmn_sentences_detailed.tsv.bz2`, `eng_sentences_detailed.tsv.bz2`, `cmn-eng_links.tsv.bz2` and `hsk3_words.csv` files from the [source inventory](SOURCES_AND_LICENSES.md) in an input directory. Run `python3 Scripts/ingest/prepare_examples.py INPUT_DIRECTORY`. The script verifies each checksum and writes `candidates.tsv` and a coverage report for daily words below three contexts. Review changes and preserve any previously saved sentence IDs before updating `snapshots/examples.tsv` and its hash in the importer.

Candidate selection uses token boundaries, CC-CEDICT spelling and reading, then SUBTLEX-CH word frequency and context diversity. The daily set must have at least two examples per word. Grammatical entries retain their four explicit examples. Ambiguous or absent matches can leave other words without examples.
