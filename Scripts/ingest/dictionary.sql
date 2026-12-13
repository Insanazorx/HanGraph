PRAGMA foreign_keys = ON;
PRAGMA user_version = 5;

CREATE TABLE source(
  id TEXT PRIMARY KEY, title TEXT NOT NULL, version TEXT NOT NULL,
  license TEXT NOT NULL, url TEXT NOT NULL, credit TEXT NOT NULL
);
CREATE TABLE entry(
  search_id INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL CHECK(kind IN ('character','word')),
  glyph TEXT NOT NULL, gloss TEXT NOT NULL, preview TEXT NOT NULL,
  priority INTEGER NOT NULL, joyo INTEGER NOT NULL DEFAULT 0,
  strokes INTEGER, radicals TEXT, source TEXT NOT NULL REFERENCES source(id)
);
CREATE INDEX entry_grid ON entry(priority) WHERE kind='character';
CREATE TABLE character_frequency(
  entry TEXT PRIMARY KEY REFERENCES entry(id),
  occurrences INTEGER NOT NULL CHECK(occurrences >= 0),
  source TEXT NOT NULL REFERENCES source(id)
) WITHOUT ROWID;
CREATE TABLE form(
  entry TEXT NOT NULL REFERENCES entry(id), glyph TEXT NOT NULL, role TEXT NOT NULL,
  source TEXT NOT NULL REFERENCES source(id), PRIMARY KEY(entry, glyph, role)
) WITHOUT ROWID;
CREATE TABLE reading(
  entry TEXT NOT NULL REFERENCES entry(id), system TEXT NOT NULL,
  value TEXT NOT NULL, ordinal INTEGER NOT NULL, property TEXT NOT NULL,
  source TEXT NOT NULL REFERENCES source(id), PRIMARY KEY(entry, system, value)
) WITHOUT ROWID;
CREATE TABLE variant(
  entry TEXT NOT NULL REFERENCES entry(id), target TEXT NOT NULL REFERENCES entry(id),
  property TEXT NOT NULL, source TEXT NOT NULL REFERENCES source(id),
  PRIMARY KEY(entry, target, property)
) WITHOUT ROWID;
CREATE INDEX variant_target ON variant(target);
CREATE TABLE japanese_form(
  entry TEXT NOT NULL REFERENCES entry(id), target TEXT NOT NULL REFERENCES entry(id),
  via TEXT NOT NULL REFERENCES entry(id), evidence TEXT NOT NULL,
  source TEXT NOT NULL REFERENCES source(id), PRIMARY KEY(entry,target,via)
) WITHOUT ROWID;
CREATE TABLE phonetic_component(
  component TEXT NOT NULL, entry TEXT PRIMARY KEY REFERENCES entry(id),
  source TEXT NOT NULL REFERENCES source(id)
) WITHOUT ROWID;
CREATE INDEX phonetic_group ON phonetic_component(component);
CREATE TABLE daily_word(
  entry TEXT PRIMARY KEY REFERENCES entry(id), occurrences INTEGER NOT NULL CHECK(occurrences>0),
  pos TEXT NOT NULL, source TEXT NOT NULL REFERENCES source(id)
) WITHOUT ROWID;
CREATE TABLE grammar_entry(
  entry TEXT PRIMARY KEY REFERENCES entry(id), category TEXT NOT NULL, ordinal INTEGER NOT NULL UNIQUE
) WITHOUT ROWID;
CREATE TABLE example_sentence(
  id TEXT PRIMARY KEY, sentence TEXT NOT NULL UNIQUE, pinyin TEXT NOT NULL, english TEXT NOT NULL,
  source TEXT NOT NULL REFERENCES source(id),
  chinese_id INTEGER, chinese_author TEXT, english_id INTEGER, english_author TEXT
) WITHOUT ROWID;
CREATE TABLE entry_example(
  entry TEXT NOT NULL REFERENCES entry(id), ordinal INTEGER NOT NULL CHECK(ordinal BETWEEN 1 AND 4),
  example TEXT NOT NULL REFERENCES example_sentence(id), start INTEGER NOT NULL CHECK(start>=0),
  PRIMARY KEY(entry,ordinal), UNIQUE(entry,example)
) WITHOUT ROWID;
CREATE TABLE historical(
  entry TEXT NOT NULL REFERENCES entry(id), system TEXT NOT NULL, value TEXT NOT NULL,
  reference TEXT NOT NULL, source TEXT NOT NULL REFERENCES source(id),
  PRIMARY KEY(entry, system, value, reference)
) WITHOUT ROWID;
CREATE TABLE compound(
  character TEXT NOT NULL REFERENCES entry(id), word INTEGER NOT NULL REFERENCES entry(search_id),
  PRIMARY KEY(character, word)
) WITHOUT ROWID;
CREATE TABLE exact(
  key TEXT NOT NULL, entry INTEGER NOT NULL REFERENCES entry(search_id), strength INTEGER NOT NULL,
  PRIMARY KEY(key, entry)
) WITHOUT ROWID;
CREATE VIRTUAL TABLE lookup USING fts5(
  forms, readings, gloss, content='', tokenize='unicode61 remove_diacritics 2', prefix='2'
);

CREATE TABLE pattern(
  id TEXT PRIMARY KEY, system TEXT NOT NULL, coda_from TEXT NOT NULL, coda_to TEXT NOT NULL,
  source TEXT NOT NULL REFERENCES source(id)
);
CREATE TABLE pattern_example(
  pattern TEXT NOT NULL REFERENCES pattern(id),
  entry TEXT NOT NULL, historical_system TEXT NOT NULL, historical_value TEXT NOT NULL,
  historical_reference TEXT NOT NULL, modern_system TEXT NOT NULL, modern_value TEXT NOT NULL,
  contrast INTEGER NOT NULL CHECK(contrast IN (0,1)), ordinal INTEGER NOT NULL,
  PRIMARY KEY(pattern, entry, historical_reference, modern_value),
  FOREIGN KEY(entry, historical_system, historical_value, historical_reference)
    REFERENCES historical(entry, system, value, reference),
  FOREIGN KEY(entry, modern_system, modern_value) REFERENCES reading(entry, system, value)
);
CREATE INDEX pattern_example_entry ON pattern_example(entry, contrast);
