# Decisions

- iPhone portrait and iOS 17 minimum. SwiftUI with Swift 6, structured concurrency and a native navigation stack per tab.
- The core package uses system SQLite and bundled snapshots. Local package dependencies build without pulling code from a remote package registry.
- Main character coverage is the union of all SUBTLEX-CH Hanzi, the 2013 TGH level one list, the Jōyō list and documented direct variants. Mandarin subtitle count sets the browse order. Word-level entries use the full dated CC-CEDICT export. Initial language coverage follows the available source properties for each glyph.
- FSRS 6 uses upstream weights, short-term steps and 90% target retention. Fuzz is disabled for deterministic scheduling. Study uses one active schedule per entry, revealing Mandarin and meaning together.
- Historical functionality starts with sourced Guǎngyùn records and a small set of explicit codas. Additional historical rules, Old Chinese, paleographic glyphs, audio and Japanese loan strata require suitable evidence and redistribution terms.

## Verified slice

The iOS release target builds. The iPhone Duo end-to-end test covers list creation, entry search and selection, the character grid, Sino-Korean in character detail, bookmarking, Sound navigation, adding cards, revealing and rating a card, and reopening persisted lists. Nine core tests and five import tests pass with the frequency changes. The original scheduler check passed 105 vendored tests. Regeneration from the pinned input archives produced a byte-identical dictionary.

The current slice adds Mandarin frequency bands and curated `−k` and `−t` correspondences for Sino-Korean, Sino-Vietnamese and Japanese on’yomi.
