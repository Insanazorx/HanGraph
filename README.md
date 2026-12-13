# HanGraph

An offline iPhone dictionary and review app for Hanzi and Sino-Xenic readings. Requires iOS 17 or later.

## First build

From the repository root, generate the bundled dictionary before opening Xcode or running tests.

```sh
python3 Scripts/ingest/build_dictionary.py
```

The script uses the Python 3 standard library with SQLite FTS5 and the pinned archives in `Scripts/ingest/snapshots/`. It works offline and writes `Resources/Dictionary.sqlite` locally. Run it again when the dictionary inputs change.

Open [HanGraph.xcodeproj](HanGraph.xcodeproj) in Xcode, choose the **HanGraph** scheme and an iPhone simulator, then press Run. For a physical iPhone, select your development team under Signing & Capabilities.

## Using HanGraph

- **Search** — enter Hanzi, a reading, or an English gloss. Select **Chars** or **Words** to narrow results.
- **Chars** — tap a Mandarin frequency range to browse it or its play button to review it immediately. The same play button appears in the grid toolbar. Choose **Jōyō** from the index toolbar or search **Phonetic Components** for a shared component such as 青. Character details show sourced Japanese forms.
- **Daily Word** — allow notifications to receive a frequent Mandarin word with tone-marked Pinyin and an English sense at 09:00 local time. Tap to open the word. Manage notifications in **Lists → Settings**.
- **Grammatical Particles** — open the [grammar list](Resources/Grammatical%20Particles.json) under **Lists**. Tap a group name to jump between functions. The play button in a group reviews that group. The toolbar button reviews the entire list. Each bundled grammar entry has four practice sentences under **Examples**. Tap any Hanzi to open its character entry.
- **Examples** — read Pinyin above the Hanzi and English below. Tap the speaker to play or stop the whole sentence. Tap the list icon to save the sentence, or select individual characters and choose a list. **New List** creates a list containing that selection.
- **Lists** — create a list with **+**. Open **Jōyō × Mandarin** for all shared glyphs in subtitle frequency order. Entries can also be bookmarked, annotated, or added to a list from the detail screen.
- **Study** — tap a card to flip it over and reveal Mandarin and meaning together. Tap the answer for dictionary details. Drag either face left for Forgot or right for Remembered. **Lists → Settings** exports and restores progress.

Try searching for **國**, **guo2**, **コク**, **quốc**, or **국**. The **Sound** screen for **國** includes sourced Middle Chinese records and four curated reflexes of `−k`. Open **日** to compare the `−t` reflexes in Korean, Vietnamese, and Japanese. The speaker beside a character plays the iOS Mandarin voice. For characters with several readings, iOS chooses the reading. The app ships its dictionary and scheduler and uses no account.

## Checks

With Xcode selected:

```sh
swift test
python3 -m unittest discover -s Tests/ImportTests
xcodebuild -scheme HanGraph -destination 'platform=iOS Simulator,name=YOUR_SIMULATOR' test
```

See [sources and licenses](docs/SOURCES_AND_LICENSES.md), [design reference](docs/UI_REFERENCE.md), [phonology method](docs/PHONOLOGY_METHOD.md), and [data model](docs/DATA_MODEL.md).
