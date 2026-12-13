# UI reference

The four original views of renzo Inc.’s Japanese app and the three additional deck references are stored verbatim in `reference-ui/`. Measurements here are HanGraph design choices. The images show dark mode.

| Reference | Observed interaction and hierarchy | HanGraph implementation |
| --- | --- | --- |
| `ListsMenu.jpeg` | Centered inline title. Settings at leading edge, creation and more actions at trailing edge. Icon, title, secondary count and chevron in each row. Fine inset separators. Fixed tab bar. | Native navigation and list rows with accent SF Symbols and inline counts. History, Notes, Favorites and user lists. Settings and creation in the toolbar. Swiping a custom list left reveals Delete. |
| `AllCharactersView.jpeg` | Five equal columns, centered glyphs, full-width tap regions, little chrome. A range title and a flat section strip above the grid. | Five columns with a 67-point minimum cell height and a scalable 33-point glyph. The character index opens one Mandarin frequency range at a time. The inline title shows that range. Jōyō remains available from the index toolbar. Accessibility text sizes use three columns. |
| `An example List.jpeg` | Title and add control in the toolbar. Full list title wraps in the content. A bold glyph and accent reading share the first line. The gloss appears below in gray; separators distinguish entries. | Compact shared result row with semibold glyph, accent Mandarin and two lines of secondary gloss. The add control opens dictionary search. The play control starts a review for that list. Long list names wrap above the entries. Swiping an entry right reveals Delete. |
| `SRSCards.jpeg`, `StudyDeckRest.jpeg` | Full-screen session with close, progress, list name, and remaining count. At rest, the colored cards have a centered glyph and thin visible layers under the top card. | Close and real session progress at the top. Cards cycle through red, green, blue, yellow and orange. The top card rests a little up and left. Tap once to reveal and again to open the dictionary entry. |
| `StudyDeckLeft.jpeg`, `StudyDeckUp.jpeg` | Moving the card rotates its surface and exposes the next card beneath it. The photos show movement in two directions. | The card follows both axes. Release in a side zone to grade. Left records Again and right records Good. Release elsewhere to return the card. System Reduce Motion skips rotation and the exit animation. |

## Tokens

- System text styles, system foregrounds and backgrounds, a dynamic cool red accent, SF Symbols and .plain native list separators.
- Minimum 46-point list row and 44-point review controls. Reading labels and values align in two columns at standard text sizes and stack at accessibility sizes.
- Tabs are Search, Chars, Pinyin Chart, Lists and Study. Evidence, sources and maintenance actions are reachable through drill-down and toolbar menus.
- Semantic colors support both system appearances. Font and icon assets are supplied by the platform.

## Simulator comparison

The dark-mode end-to-end run on the iPhone Duo simulator captured [lists](qa/lists.png), [list detail](qa/list-detail.png), the [frequency index](qa/character-ranges.png) and [five-column grid](qa/character-grid.png), [Sound](qa/sound.png), and the [prompt](qa/study-front.png) and [answer](qa/study-answer.png) states. The list and grid preserve the reference’s compact rhythm. The frequency range and its trailing play button are separate tap targets. The grid toolbar opens the same [review deck](qa/frequency-review.png). The session header shows the rank range and remaining card count. One queued card is shown in this captured session. A larger queue exposes the layered cards. The iPhone Duo runtime positions native navigation controls on its side rail.

[Search in light mode at an accessibility text size](qa/search-large-light.png) was inspected separately with Turkish localization. The installed runtime supports iPhone Duo. Small standard iPhone dimensions and spoken VoiceOver output still need device testing.

The deck was inspected in dark mode with two cards. The front tilts up and left above the next card. Small edge hints on the front show where releasing a card records a grade. The Jōyō review was also exercised at an accessibility text size.

Pinyin Chart uses a scope row and an inline search field above vertically wrapping initial and final controls. Results appear in separate tone grids. The collection selector is a sheet, and a long press on a character opens the existing list picker through its context menu.

Chars → Phonetic Components reuses the frequency grid with five columns, compact Mandarin Pinyin under each glyph and pinned component headers. Accessibility text sizes use three columns. Character entries link directly to their group and to Japanese forms when available. Lists → Settings contains the Daily Word switch and the scheduled time.

Grammatical Particles uses the same five-column grid with a single cell per dictionary entry. Pinned section headers open a group menu and a separate play action for each function. The toolbar play action keeps its full-list scope. A tap opens the entry. Touch and hold for Delete, or choose Show Rows in the actions menu for definitions and swipe actions.

The [example rows](qa/grammar-examples.png) wrap at character boundaries. Each Hanzi occupies a single em with tone-marked Pinyin above and a shared translation below. The controls move below the text at accessibility sizes. The [list picker](qa/sentence-selection.png) offers the whole sentence or distinct characters in original order. [Sentence cards](qa/sentence-card.png) wrap the prompt and reveal Pinyin with English. The target is accented. Every Hanzi has a separate action, including the two adjacent 轻 in the first sentence. The [revealed card](qa/grammar-answer.png) uses a vertical-axis flip with a content change at the midpoint. Reduce Motion skips the flip. Horizontal drag and edge grading remain available on both faces.

The dark-mode simulator screenshots show [the grammar grid](qa/grammar-grid.png), [a phonetic group](qa/phonetic-components.png) and [the scheduled notification time](qa/daily-word.png). Both grids keep the reference's five-column rhythm and add compact tone-marked readings. The UI test measures the first five cells on one row and the sixth on the next, opens the first entry and starts a review.

The character detail [Words section](qa/character-compounds.png) and [More Words](qa/more-words.png) use the same layout. The Mandarin reading from the whole word appears in red above its Hanzi and the English gloss appears below. Mixed scripts or unequal syllable counts use a single reading above the whole word. A tap anywhere on a row opens the word. Simulator checks covered 国 → More Words → 中国 and a sentence saved to a custom list and reviewed in FSRS.
