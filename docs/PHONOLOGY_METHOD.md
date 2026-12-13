# Phonology method

The **Sound** screen displays Mandarin Pinyin, Cantonese Jyutping, Japanese on’yomi, Vietnamese Quốc ngữ and Sino-Korean Hangul. Japanese readings retain their source kana or romaji. The app excludes kun’yomi from detail and search.

**Middle Chinese** displays PHONO-ML’s Baxter-notation transcriptions of the Guǎngyùn tradition, linked to their dataset reference numbers. Unihan `kFanqie` gives historical two-character reading spellings, and `kSBGY` locates textual records. The database retains multiple transcriptions and their distinct references for polyphonic characters.

| Middle Chinese coda | Cantonese | Sino-Korean | Sino-Vietnamese | Japanese on’yomi |
| --- | --- | --- | --- | --- |
| −k | −k, e.g. 國 `gwok3` | −ㄱ, e.g. 國 `국` | −c / −ch, e.g. 國 `quốc`, 白 `bạch` | −ク / −キ, e.g. 國 `コク`, 石 `セキ` |
| −t | | −ㄹ, e.g. 日 `일` | −t, e.g. 日 `nhật` | −チ / −ツ, e.g. 日 `ニチ`, 月 `ゲツ` |

The Cantonese row follows the checked-tone discussion in [Cheung 2016](https://www.cuhk.edu.hk/ics/clrc/yue/25_cheung_kwan_hin.pdf). Sino-Korean draws on [Ito and Feldman 2022, §2.2, Table 2 and note 5](https://doi.org/10.1111/cogs.13115). Sino-Vietnamese draws on [Kirby and Alves 2022, Table 17](https://www.phonetik.uni-muenchen.de/forschung/publikationen/index.php?key=kirbyExploringStatisticalRegularities2022a&lang=en). The Japanese outcomes follow [Heffernan 2003, §§4.3–4.4](https://twpl.library.utoronto.ca/index.php/twpl/article/view/6220). The latter describes Go-on and Kan-on. HanGraph shows the checked modern kana as on’yomi and only makes claims about the listed coda outcomes.

An edge appears only for a curated pair of an exact historical record and an exact modern reading. Each endpoint has a database foreign key and both retain provenance. Contrasting examples use a different historical coda. The rule table preserves the historical/modern direction and distinguishes the two coda groups. The importer checks their coda shapes. A matching ending alone never creates a displayed edge.

## Jōyō × Mandarin coverage

Every entry has an assessment for Sino-Korean, Sino-Vietnamese and Japanese on’yomi. The `Proposed` label indicates agreement with a published coda pattern. The evidence screen shows the original historical records, modern readings and citation. All available Baxter records must share one supported coda and all indexed readings for that language must fit the rule. The assessment does not identify an individual donor reading, date or borrowing layer. Unsupported endings, unavailable records and ambiguities have separate statuses.

| Baxter coda | Sino-Korean | Sino-Vietnamese | Japanese on’yomi |
| --- | --- | --- | --- |
| −m | ㅁ | m | |
| −n | ㄴ | n | ン |
| −ng | ㅇ | ng, nh | |
| −p | ㅂ | p | |
| −t | ㄹ | t | チ, ツ |
| −k | ㄱ | c, ch | キ, ク |
| −j, −w, ∅ | ∅ | | |

The Sino-Korean patterns are from [Ito 2014, §3, Table 15](https://doi.org/10.11435/gengo.145.0_61). Baxter’s `-j/-w` are the glides Ito writes as `-i/-u` in coda position. The symbol ∅ indicates a syllable with no coda. For Sino-Vietnamese and Japanese the assessment uses the sources cited above. The Japanese scope includes only the listed endings attested in the relevant on’yomi strata. The data can contain modern readings from several strata, and the assessment assigns no layer. Vowel quality, onset and tone correspondences are outside this implementation.

If a Jōyō glyph lacks a direct Baxter record, its sole explicitly sourced `kJapaneseOldVariant` can supply the comparison record. The Sound screen identifies that glyph and preserves the Unicode citation. The modern readings still belong to the exact Jōyō glyph. Only the reconstruction is used in this fallback.
