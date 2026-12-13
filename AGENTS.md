# AGENTS.md — HanGraph (working title)

> Instructions for coding agents contributing to this repository.
> Product: an offline-first iPhone Hanzi dictionary, historical phonology explorer, Japanese-to-Chinese learning bridge, and FSRS spaced-repetition app.
> Owner's key requirement: **a compact, information-dense interface with almost no unnecessary words**, using screenshots of **renzo Inc.'s “Japanese” dictionary app** as the primary *visual/interaction reference* provided under `reference-ui/`.

## 0. Working agreement

You are an autonomous senior iOS engineer, data engineer, historical-linguistics-aware product designer, and test engineer. Build a working application, not a static concept or mockup. Make incremental, compilable changes. Favor small, clearly named modules, explicit models, tested data transformations, and a usable offline experience. Never invent linguistic facts, sources, audio, characters, readings, or historical evidence to fill UI gaps.

**Four reference screenshots have been supplied.** Use the original images in `reference-ui/` and the screen-by-screen notes in `docs/UI_REFERENCE.md` when refining the visual system.

### Core priorities, in order
1. Accurate, sourced linguistics and reliable persistent data.
2. Fast, unobtrusive, genuinely usable dictionary and SRS workflows.
3. Visual and interaction direction from the user-provided Japanese-app screenshots, subject to original implementation and accessibility.
4. Offline-first architecture, maintainability, performance.
5. Advanced features only when their source data and behavior are real.

### Rules you must not violate
- **NO verbose UI:** No introductions, promotional prose, large explanatory paragraphs, onboarding carousels, decorative labels, redundant headings, emoji decorations, motivational banners, or empty-state essays.
- **NO fake content:** No fabricated etymology, approximate historical IPA presented as fact, fake stroke animations, placeholder dictionary definitions posing as authentic entries, or simulated SRS progress.
- **NO blind copying:** Treat reference screenshots as design/UX guidance; do not extract proprietary assets, logos, private databases, or reuse copyrighted text and UI artwork. Produce original assets and code.
- **NO forced accounts:** The app must work fully offline without sign-in, subscriptions, or cloud dependencies.
- **NO bloated architecture:** Avoid introducing a server, microservices, web stack, or heavy dependencies without a measurable need.
- **NO premature claims:** Do not label unattested reconstructed forms “correct pronunciation” or conflate historical language stages with modern dialects.
- **NO erasing uncertainty:** Missing, conflicting, or unlicensed linguistic data must be omitted or labeled with its correct evidence status, never silently guessed.

## 1. Product definition

The app combines:
- **Hanzi dictionary:** simplified/traditional forms, readings, meaning, compounds, radical, components, stroke data when licensed, search.
- **Comparative readings:** Mandarin (Pinyin), Cantonese (Jyutping), Japanese on'yomi (including Go-on / Kan-on / Tō-on where justified), Sino-Vietnamese, and Sino-Korean (Hangul).
- **Historical phonology:** Old/Middle Chinese reconstructions with identified scholarly system, medieval reading dictionary records, phonetic series, sound-correspondence patterns, evidence and exceptions.
- **Character history:** paleographic/graphical stages, component structure, variant forms, attestation and source images when licensed.
- **Japanese Bridge:** leverage characters already familiar to a Japanese learner; track known kanji separately from learned Chinese words and readings.
- **SRS:** independent FSRS card families for recognition, Chinese pronunciation, meaning, compounds, phonetic patterns, and opt-in cross-language associations.

The product is **not** a generic chatbot or a tourist phrasebook. Its distinguishing feature is a **sourced, inspectable phonological relationship engine** connecting historical readings to modern Sino-Xenic and Chinese-language reflexes, without implying direct modern-language-to-modern-language borrowing.

## 2. Target stack and repository structure

- Platform: iPhone first; minimum **iOS 17**, adapt to newer iOS, support portrait primarily and reasonable Dynamic Type.
- App language: **Swift 6 + SwiftUI**; use async/await and explicit dependency injection. Keep primary UI native.
- Local database: **SQLite with FTS5**; prefer **GRDB.swift** if its version/license are compatible, otherwise use the system SQLite C API. Ship a generated, read-only bundled dictionary database; maintain a separate writable user database for preferences and reviews.
- Data ingestion: Python 3 scripts, repeatable and version-pinned. The app never downloads raw datasets while browsing.
- SRS: use a vetted Swift FSRS implementation after inspecting its API, version and license; adapt via an internal `SRSService` protocol. Do not hand-wave scheduling or implement a fake algorithm.
- Tests: Swift Testing/XCTest for domain, storage, FSRS and UI; Python tests for importers and graph integrity.
- Dependency management: Swift Package Manager. Use as few dependencies as possible.

Suggested tree (adapt only with clear reasons):

```text
HanGraph/
  AGENTS.md
  README.md
  HanGraph.xcodeproj/
  App/
    HanGraphApp.swift
    AppDependencies.swift
  Features/
    Search/
    Character/
    Sound/
    History/
    Study/
    Lists/
    Settings/
  Domain/
    Models/
    Services/
    Phonology/
    SRS/
  Data/
    SQLite/
    Repositories/
    ImportContracts/
  DesignSystem/
    Tokens/
    Components/
  Resources/
    Dictionary.sqlite     # generated, licensed, reproducible; not arbitrary binary dumps
  Scripts/
    ingest/
    validate/
  Tests/
    DomainTests/
    DatabaseTests/
    ImportTests/
    UITests/
  docs/
    UI_REFERENCE.md
    SOURCES_AND_LICENSES.md
    DATA_MODEL.md
    PHONOLOGY_METHOD.md
    DECISIONS.md
  reference-ui/             # user screenshots placed here when provided
```

Keep domain logic independent of SwiftUI. Repository and phonology services should be testable without launching the app. Avoid singletons for mutable state.

## 3. Screenshot-driven design workflow — highest priority for GUI

The user will send screenshots of **renzo Inc.'s “Japanese”** app. These become the **primary visual and interaction reference** for the GUI.

When screenshots are received:
1. Store them under `reference-ui/` with descriptive names; do not modify or redistribute source screenshots.
2. Inspect **every** screenshot carefully: navigation hierarchy, typography, line-height, row density, border/separator treatment, color, selected states, iconography, search-bar behavior, list/detail relationship, use of whitespace, and native interactions.
3. Create/update `docs/UI_REFERENCE.md` with a **screen-by-screen** inventory, design tokens inferred from the images, reusable components, and any uncertainty. Do not state precise pixel/font values as facts if they cannot be determined.
4. Build **original SwiftUI components** matching the *interaction principles and restrained feel*, not a pixel-for-pixel copy of protected artwork or branding.
5. Compare screenshots of the running app against the user's references. Record material differences and correct them through short iterations.
6. If examples conflict, prioritize screenshots for their corresponding screen and explicit user instructions over your own preferences.
7. Never add UI chrome simply because modern design trends suggest it. No gradients, oversized cards, giant hero characters in search results, verbose helper text, or unnecessary onboarding unless the supplied screenshots specifically establish a need.

**Before screenshots arrive:** use a conservative iOS dictionary baseline: standard navigation, compact searchable rows, obvious typographic hierarchy, separators, restrained color, minimal chrome. Do not claim it is an exact Renzo-based layout.

### UI copy and density contract
- Interface text must be **brief and functional**. Prefer `Search`, `Words`, `Chars`, `Sound`, `History`, `Study`, `Lists`, `Add`, `Edit`, `Again`, `Hard`, `Good`, `Easy`, `Due` over sentences.
- Visible screen title is usually 1–2 words; visible filter is usually one word. Hide supporting detail behind disclosure or a secondary screen.
- Prefer native SF Symbols with accessibility labels to icon + long label combinations.
- Avoid duplicating the same meaning, language name, or action in a header and the adjacent row.
- Choose **compact list rows** with tight but touch-safe spacing; all tap targets should meet the iOS recommended accessible dimensions (aim at 44 × 44 pt without forcing 44-pt visible rows where a larger hit region works).
- Reading tables must align labels and values. Use typography, spacing and light separators, not a field of rounded cards.
- **Content density is not visual clutter.** Show key data first, progressively disclose secondary scholarship.
- Default concise English UI labels; design for future Turkish/English localization, and keep multilingual linguistic strings as data. Use `String Catalogs` / localized resources; do not hardcode phrases into core components.
- Dark mode and Dynamic Type must work; VoiceOver must pronounce language and reading context intelligibly.

### Planned information architecture (subject to screenshot review)
- Main: `Search` · `Study` · `Lists` (only as many tabs as are truly necessary).
- Search: live result list (characters and words), filter/scope, history and favorites when useful.
- Character detail: identity + variants + meaning at top; compact reading table immediately visible; segmented detail areas `Words` / `Sound` / `Form` or whichever grouping most closely matches the reference.
- Sound view: multi-language readings, ancestral reconstruction evidence, correspondences and exceptions; each edge/correspondence tappable for supporting examples.
- History view: chronological glyphs only where attested; variants and component explanation; provenance accessible without occupying permanent screen space.
- Study: due count, queue, minimal flip/reveal and four FSRS review buttons; no gamified decorations.

## 4. Dictionary and language data

The **Chars** tab opens Mandarin corpus frequency bands at ranks `1–99`, `100–249`, `250–499` and `500–1000`, then 500 ranks at a time. Every bundled Hanzi appears in one band. Keep glyph counts independent and put characters with zero observations at the end, using Unicode scalar order to resolve equal counts.

### Candidate sources — confirm terms and freeze versions before import
- Unicode Unihan (`https://www.unicode.org/reports/tr38/`, `https://www.unicode.org/Public/UCD/latest/ucd/Unihan.zip`): ideographic codepoints, variants, readings and structural fields; validate available property names against the *downloaded version*.
- CC-CEDICT (`https://www.mdbg.net/chinese/dictionary?page=cc-cedict`): Chinese headwords, Pinyin and English glosses.
- KANJIDIC2 / JMdict (EDRDG): Japanese readings, reference data and words, subject to their relevant licenses and attribution.
- Scholarly historical-phonology datasets with explicit redistribution permission: Middle/Old Chinese reconstructions and reading dictionary sources, ideally preserving competing reconstructions and citations.
- Character geometry, handwritten input, SVG/vector glyphs and ancient script imagery **only** from sources with verified permissions.
- Frequency lists: attach a named corpus, edition and frequency metric; never present arbitrary ranking as an official “most common” list.

**Before bundling any source:** review license, attribution, share-alike implications, redistribution rights, version and downstream transformations. Write `docs/SOURCES_AND_LICENSES.md`, including URLs, licenses, attribution notice, release/version/date, and whether assets may be bundled. A link to a repository is not proof that its contents can be redistributed. Never scrape Renzo's dictionary or copy its proprietary content.

### Data model — conceptually separate these entities
- `Character`: Unicode scalar/codepoint, canonical display form and codepoint metadata.
- `GlyphVariant`: cross-references for traditional, simplified, shinjitai, semantic variants, compatibility forms, context and source; **many-to-many**, not simplistic one-to-one.
- `Reading`: language, variety, romanization/script, normalized lookup form, tone, reading class, period, usage notes and source.
- `ReadingLayer`: e.g. Japanese Go-on/Kan-on/Tō-on; do not assign layers without evidence.
- `Lexeme`: word-level identity and language; `LexemeForm` for written variants, readings and gloss senses. A character's standalone reading cannot always be assigned to every word containing it.
- `Sense`: gloss, part of speech where available, language, provenance.
- `HistoricalForm`: historical stage, proposed phonemic/phonetic form, reconstruction system, scholar/edition, notation, attested vs reconstructed flag and source.
- `PhoneticSeries` and `ComponentRelation`: structural phonetic/semantic families; keep glyph decomposition distinct from etymological derivation.
- `CorrespondenceRule`: source period/segment/environment -> observed later outcome, scope, supporting examples, counterexamples, source and confidence/status.
- `RelationshipEvidence`: links a claim to precise records and sources; evidence may disagree.
- `GlyphAttestation`: period/script, image or transcription, repository, date uncertainty, license and descriptive metadata.
- `Deck`, `Card`, `CardState`, `ReviewLog`, `LearningPreference`, `KnownJapaneseCharacter` in the **writable user DB**.

All historical claims must carry a source and attribution; derived suggestions must be distinguishable from verified readings. Keep source fields/version at record level or via a stable foreign key. Unicode variants and Japanese glyph differences must never be silently merged by normalization.

### Search contract
Search must support:
- Hanzi in simplified/traditional variants and Japanese variant forms.
- Chinese Pinyin with/without tone marks or tone digits (`guo`, `guó`, `guo2`).
- Cantonese Jyutping with/without tone digits; preserve original tone reading in results.
- Sino-Japanese on'yomi lookup in kana and romaji. Omit kun'yomi from the app and search index.
- Vietnamese Quốc ngữ with and without diacritics as an additional lookup key; retain canonical accent/tone output.
- Hangul for sourced Sino-Korean readings, and English/Turkish gloss search **only for glosses actually in the database**.
- Unicode-sensitive segmentation, FTS5-prefix lookup, exact-first ranking, then corpus-frequency/relevance ranking.

Store original orthography and separate normalized index fields; **never replace stored linguistic data with ASCII-folded search keys**. Test collisions and polyphonic characters.

## 5. Phonological relationship engine — core intellectual feature

Do **not** implement the engine as a list of visually connected modern pronunciations with guessed arrows.

### What the graph means
- Nodes: historically contextualized readings (language + era/variety + reading layer + source), phonological features/segments, and optional reconstructed proto-forms.
- Edges: evidenced correspondence or documented borrowing/adaptation paths, with direction, time, conditioning environment and source.
- A modern Mandarin reading is **not** automatically the ancestor of the Japanese, Cantonese, Vietnamese or Korean reading of the same character.
- Middle Chinese is a *reconstructed scholarly system or reading-dictionary tradition*, not one verified recording of a unified spoken language. Expose the reconstruction system used.
- Chinese character graph, phonetic component family, lexeme and phonological family are distinct structures.

### MVP engine behavior
1. Retrieve sourced readings for the current character and selected words. Include Sino-Korean readings in the comparison when available, and require the same record-level evidence for any Sino-Korean correspondence as for other languages.
2. Retrieve historical forms for the current character, if supported by licensed data.
3. Extract segment features relevant to curated rules (e.g. historical syllable-final stop classes, initials, rhymes, tone categories) without making unsupported generalizations.
4. Match a **curated** correspondence rule only if the period, environment, borrowing layer and language context meet its scope.
5. Display a compact relation diagram/table, a brief one-sentence explanation **only when useful**, several verifiable linked character/word examples and notable exceptions.
6. Clearly label evidence as `Attested`, `Reconstructed`, or `Proposed`; provide accessible bibliographic details on tap.
7. If evidence is absent or contested, show readings without drawing a causal connection. Use `—` or omit unavailable fields rather than making up forms.

### Example phonological pattern to test (not a universal rule)
Historical final stop `*-k` has reflexes or adaptations including Cantonese `-k`, some Sino-Japanese `-ku/-ki`, and Vietnamese `-c/-ch`, while Mandarin varieties often lose historical stop codas. Validate each illustrative character against corpus records and reading layer before showing it. Separate loan strata and environment-specific exceptions. Avoid claiming that one modern language is globally “closest to Middle Chinese.”

### Validation
- Every asserted arrow must be traceable to at least one evidence/source record.
- Regression fixtures include polyphonic characters, multiple Japanese on'yomi readings, variant conflicts, missing Old Chinese reconstructions, conflicting reconstructions and historical exceptions.
- Test that the engine produces **no relation** rather than a confident guess for insufficient evidence.
- Keep interpretations in `docs/PHONOLOGY_METHOD.md`; scholarly correctness outranks visual elegance.

## 6. Character history

Build a timeline only with real attestations/representations:
- oracle-bone, bronze, seal, clerical, regular script where available and historically applicable;
- context-dependent simplified/traditional/Japanese variants;
- annotated component structure with a clear distinction between *current graphical decomposition*, *historical formation* and *folk etymology*.

Do not generate ancient character drawings or claim an unattested glyph is historical. If an attestation is missing, skip that era. Each displayed artifact has source, date/period uncertainty and license metadata.

## 7. Japanese Bridge

- Allow importing/selecting known Japanese kanji (e.g. Jōyō-based selection) **without equating knowing a glyph to knowing its Chinese reading or meaning**.
- Display `Known JP` subtly, rather than giving every item a large badge.
- Provide mappings for Japanese shinjitai/traditional/simplified and reading-level correspondence where evidence exists.
- Prioritize new Hanzi learned from previously known Japanese kanji when sorting lessons, but do not distort frequency results or fabricate equivalences.
- Track `knownJapaneseGlyph`, `knownJapaneseReading`, `knownMandarinReading` and `knownChineseWord` as separate concepts.
- Default SRS learning direction can be Hanzi -> Mandarin, with opt-in Japanese/Cantonese/Vietnamese comparison cards.

## 8. SRS — FSRS, durable and transparent

- Use a real, tested FSRS scheduler (verify upstream version and parameters); adapt through `SRSService` for future changes.
- Support `Again`, `Hard`, `Good`, `Easy`; preserve review timestamps, algorithm version, scheduling parameters and histories.
- A *note* may generate several **independent cards**, each with a separate FSRS state:
  - Hanzi -> core meaning;
  - Hanzi -> Mandarin reading/tones;
  - Mandarin audio/reading -> Hanzi (only when audio/input is real);
  - Hanzi -> Sino-Japanese / Cantonese / Sino-Vietnamese comparison (optional);
  - phonological relation identification (optional, source-grounded);
  - word-level reading or meaning.
- Review buttons must persist state in the user DB immediately and survive app restarts.
- Avoid sibling-card overload: support per-note sibling burying/spacing where possible.
- Show `Due`, `New` and relevant counts compactly. No fictitious streaks or XP.
- Provide export/import of user progress in a documented format, with schema version and recovery tests.

## 9. Audio, handwriting, and optional features

**Audio**: First version may use only verified, appropriately licensed recordings for the relevant language and reading, clearly attributed. Synthetic speech must be labeled and tested; never play Mandarin audio as a Kantonese reading. No fake play buttons when audio is unavailable.

**Handwriting**: Defer until a real offline recognizer and stroke data are selected, tested and licensed. Search must be excellent without it.

**Cloud sync**: Not in MVP. Offline search, historical comparison, lists and SRS must all work with airplane mode on.

## 10. Progressive delivery plan

Work in tested vertical slices. Don't jump straight to importing every possible character.

### Milestone A — baseline app and domain contracts
- Create compilable Xcode project and module folders.
- Add restrained SwiftUI navigation and search UI with realistic **verified** sample records; mark internal test fixtures as development data.
- Define models, repository protocols, user database migrations, build/test commands.
- Write `docs/DATA_MODEL.md`, `docs/DECISIONS.md` and source/license inventory.
- Build a real character detail page with readings and source affordances.

**Done when:** app launches, shows working search/detail, data source identifiable, tests pass.

### Milestone B — dictionary import and fast search
- Version/freeze licensed Unihan + CC-CEDICT + Japanese data imports.
- Import a **small verified fixture**, then grow toward approximately **3,000 high-frequency characters** once a licensed/cited frequency source is selected.
- Add SQLite indexes/FTS5, exact and tone-insensitive lookup, glyph variant links and word search.
- Add import validation reports: coverage by language, duplicate IDs, invalid references, missing source, conflicting readings.

**Done when:** offline search works across scripts, results are real, and data provenance is inspectable.

### Milestone C — Japanese Bridge and SRS
- Implement known-kanji tracking and Japanese/Hanzi variant linking.
- Add independent FSRS cards, scheduling, persistence, review log, due count and export/import.
- Add tests for restarts, timezones/DST and scheduling edge cases.

**Done when:** a real learning session is available in airplane mode and review state survives restart.

### Milestone D — historical phonology and relationship engine
- Ingest a scholarly, redistributable historical dataset and record reconstruction methods.
- Implement an initial **small curated corpus** of phonological correspondences with examples and exceptions.
- Show comparison and explainable evidence; avoid guessed connections.
- Add gold-standard tests for genuine historical correspondence and counterexamples.

**Done when:** the sound view teaches a real, sourced pattern and handles unavailable/contested evidence correctly.

### Milestone E — character history and screenshot polish
- Add licensed historical glyph records, etymology and graphical variants.
- Review all user-provided screenshots and implement matching *design principles* in original SwiftUI.
- Check accessibility, performance and usability of compact lists on iPhone.

**Done when:** UI is faithful in density and interaction to the reference direction, without clutter or copied assets.

### Milestone F — expansion
- Expand character/word coverage, Sino-Korean coverage and additional dialects, multiple reconstruction systems, audio, handwriting and advanced phonetic-family exploration, **only where source quality permits**.

## 11. Quality bars

### Minimum checks for each change
- Project builds (or, where unavailable, report that it was not compiled and why).
- No regression in basic search, detail, bookmark, review persistence.
- Database migration tested using a previous-version user DB.
- Every imported reading and historical form points to a source.
- No dangling relationship-edge IDs or cross-script normalization bugs.
- VoiceOver, large text, dark mode and small iPhone width inspected for affected screens.
- UI copy checked: can any visible sentence/heading/chip be removed without harming comprehension? If yes, remove it.

### Performance targets (measure on iPhone, don't claim without tests)
- Warm offline search should feel immediate; target under ~100 ms for indexed typical queries on supported phones.
- Search must not block the main actor; result changes should be cancelable/debounced sensibly.
- Character detail must open without making network requests.
- Dictionary bundled DB is read-only; user progress remains isolated from data updates.
- Large import/build processes run offline via scripts, not in the UI at app launch.

### Documentation and reporting
After each milestone report, briefly:
1. What works (with concrete paths/screens).
2. What was actually tested (commands/results).
3. Known missing data, unresolved licenses or accuracy caveats.
4. The next smallest working slice.

Do not use generic status updates or claim completion based on mockups. If blocked by missing screenshots, proceed with data/functional work and mark GUI fidelity as pending.

## 12. First coding task — execute without asking for generic clarification

1. Inspect the repository and available Xcode toolchain; do not overwrite existing code casually.
2. If empty, scaffold the iOS SwiftUI project, architecture folders, minimal design tokens and an accessible **compact** dictionary search/detail flow.
3. Create schema and migrations for dictionary records, readings, variants, sources, user notes and review state.
4. Seed only verifiable data or explicitly labeled internal fixtures; write tests for variant/reading search and provenance.
5. Establish repeatable scripts for dataset ingestion and license inventory.
6. Implement the smallest working vertical slice (Search -> Character -> Readings -> Add to Study).
7. Once the user's Renzo reference screenshots are provided, prioritize `docs/UI_REFERENCE.md`, compare the app and immediately refine UI spacing, navigation, typography, rows and controls accordingly.

**Definition of success:** A real, fast, offline iPhone dictionary that feels as effortless as a mature Japanese dictionary, while offering rigorous Chinese/Sino-Japanese/Sino-Vietnamese/Cantonese historical comparisons and reliable spaced repetition. Less UI text; more meaningful data.
