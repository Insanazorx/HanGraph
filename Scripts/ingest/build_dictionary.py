#!/usr/bin/env python3
"""Build the offline dictionary from checked, immutable upstream snapshots."""
import argparse
from collections import defaultdict
import csv
import io
import json
import tarfile
import gzip
import hashlib
from pathlib import Path
import re
import sqlite3
import unicodedata
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SNAPSHOTS = Path(__file__).with_name("snapshots")
UNIHAN_HASH = "f7a48b2b545acfaa77b2d607ae28747404ce02baefee16396c5d2d7a8ef34b5e"
UNIHAN_VARIANTS_HASH = "4c93ea9c1f636451729a840978f1667a53886af37ba854fdcce109721c63d43e"
SUBTLEX_HASH = "03ffacc65c4d14530338c1bffb72b2e98d06ee23bed14546dc8001ab4bcbb415"
WORD_POS_HASH = "5cdd8e577c93abb22fe4151cf0e370e6fd40d6e0a694c45e2eb79b40f0a46f70"
PHONETIC_HASH = "744bb05d5b0742e9ee35c37791f94d56a173349b3367569e7ca11e510364d203"
CEDICT_HASH = "e35a8c12eca43043d8fbbfbd55e3760a6bbea588712c5af1cbbd934ae43250b5"
EXAMPLES_HASH = "e322246515d5dbf81c74944a5eb00f7aea5f56b17acaa0365720d6d3e236a157"
READINGS = {
    "kMandarin": "mandarin", "kCantonese": "cantonese",
    "kJapaneseOn": "onRomaji",
    "kVietnamese": "vietnamese", "kHangul": "korean",
}
JAPANESE_VARIANTS = {"kJapaneseOldVariant", "kJapaneseNewVariant"}
VARIANTS = {"kSimplifiedVariant", "kTraditionalVariant", "kCompatibilityVariant", "kZVariant"}


def verified(path, digest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Snapshot checksum mismatch: {path}")
    return path


def fields(archive, filename):
    with archive.open(f"Unihan_{filename}.txt") as stream:
        for raw in stream:
            line = raw.decode("utf-8").strip()
            if line and not line.startswith("#"):
                code, prop, value = line.split("\t")
                yield int(code[2:], 16), prop, value


def char_id(code):
    return f"U+{code:04X}"


def fold(text):
    decomposed = unicodedata.normalize("NFD", text.lower())
    return "".join(ch for ch in decomposed if not unicodedata.combining(ch)).replace("đ", "d")


def numbered(value):
    tones = {"\u0304": "1", "\u0301": "2", "\u030c": "3", "\u0300": "4"}
    tone = "5"
    glyphs = []
    for ch in unicodedata.normalize("NFD", value):
        if ch in tones:
            tone = tones[ch]
        else:
            glyphs.append(ch)
    return unicodedata.normalize("NFC", "".join(glyphs)).lower() + tone


def hiragana(value):
    return "".join(chr(ord(ch) - 0x60) if "ァ" <= ch <= "ヶ" else ch for ch in value)


def reading_keys(system, value):
    keys = [(value.lower(), 95)]
    if system == "mandarin":
        # CC-CEDICT stores numbers; Unihan stores accent marks.
        plain = re.sub(r"(?<=[a-zü])[1-5]", "", fold(value.replace("u:", "ü")))
        nums = value.lower().replace("u:", "ü") if re.search(r"[1-5]", value) else numbered(value)
        keys += [(nums, 95), (nums.replace("ü", "v"), 95), (nums.replace("ü", "u:"), 95),
                 (plain, 80), (plain.replace(" ", ""), 80), (nums.replace(" ", ""), 95)]
        if re.search(r"[1-5]", value) and ":" not in value.replace("u:", ""):
            marked = " ".join(pinyin_marks(syllable) for syllable in nums.split())
            keys += [(marked, 95), (marked.replace(" ", ""), 95)]
    elif system == "cantonese":
        keys.append((value.rstrip("123456"), 80))
    elif system == "vietnamese":
        keys.append((fold(value), 80))
    elif system == "on":
        keys.append((hiragana(value), 85))
    return keys


def pinyin_marks(token):
    token = token.replace("u:", "ü").replace("U:", "Ü")
    if not re.fullmatch(r"[a-zA-ZüÜ]+[1-5]", token):
        return token
    letters, tone = token[:-1], int(token[-1])
    if tone == 5:
        return letters
    lower = letters.lower()
    vowels = [i for i, ch in enumerate(lower) if ch in "aeiouü"]
    if not vowels and lower in {"m", "n", "ng", "hm", "hng"}:
        vowels = [int(lower.startswith("h"))]
    if not vowels:
        return token
    accent_at = next((lower.index(ch) for ch in "ae" if ch in lower), None)
    if accent_at is None:
        accent_at = lower.index("ou") if "ou" in lower else vowels[-1]
    marked = letters[:accent_at + 1] + ("\u0304", "\u0301", "\u030c", "\u0300")[tone - 1] + letters[accent_at + 1:]
    return unicodedata.normalize("NFC", marked)


def display_pinyin(value):
    return re.sub(r"[a-zA-Z:]+[1-5]", lambda match: pinyin_marks(match[0]), value)


def insert_index(db, search_id, forms, readings, gloss, aliases=()):
    exact = dict.fromkeys(forms, 110)
    reading_terms = set()
    for system, value in readings:
        for key, rank in reading_keys(system, value):
            exact[key] = max(exact.get(key, 0), rank)
            reading_terms.add(key)
    for glyph in aliases:
        exact.setdefault(glyph, 55)
    for glyph in forms:
        exact[glyph.lower()] = 110
    db.executemany("INSERT INTO exact VALUES(?,?,?)",
                   ((key, search_id, rank) for key, rank in sorted(exact.items()) if key))
    db.execute("INSERT INTO lookup(rowid,forms,readings,gloss) "
               "VALUES(?,?,?,?)",
               (search_id, " ".join(forms), " ".join(sorted(reading_terms)), fold(gloss)))


def subtitle_counts(path):
    with path.open(encoding="gb18030", newline="") as stream:
        # The publisher includes corpus size and context count before the TSV header.
        next(stream)
        next(stream)
        counts = {}
        for row in csv.DictReader(stream, delimiter="\t"):
            glyph = row["Character"]
            if len(glyph) != 1 or not unicodedata.name(glyph, "").startswith(
                ("CJK UNIFIED IDEOGRAPH-", "CJK COMPATIBILITY IDEOGRAPH-")
            ):
                continue
            code = ord(glyph)
            count = int(row["CHRCount"])
            if code in counts or count <= 0:
                raise ValueError(f"Invalid SUBTLEX-CH count: {glyph}")
            counts[code] = count
    if not counts:
        raise ValueError("SUBTLEX-CH character counts are empty.")
    return counts


def import_characters(db, archive, japanese_archive, counts, example_codes):
    data = defaultdict(dict)
    for filename in ("Readings", "Variants", "OtherMappings", "IRGSources", "DictionaryIndices"):
        for code, prop, value in fields(archive, filename):
            if prop in READINGS or prop in VARIANTS or prop in {
                "kDefinition", "kJapanese", "kTGH", "kJoyoKanji", "kRSUnicode",
                "kTotalStrokes", "kFanqie", "kSBGY", "kHanyuPinlu", "kHanyuPinyin", "kJis0",
            }:
                data[code][prop] = value

    for code, prop, value in fields(japanese_archive, "Variants"):
        if prop in JAPANESE_VARIANTS:
            data[code][prop] = value

    tgh = {code: int(props["kTGH"].split(":")[-1]) for code, props in data.items() if "kTGH" in props}
    base = {code for code, rank in tgh.items() if rank <= 3500}
    joyo = {code for code, props in data.items() if props.get("kJoyoKanji") == "2010"}
    # Keep the JIS compatibility variants in the dictionary without counting them as official entries.
    base |= {code for code, props in data.items() if "kJoyoKanji" in props} | counts.keys()
    if not example_codes.issubset(data):
        raise ValueError("Example contains a character with no Unihan record")
    base |= example_codes
    variants = []
    for code, props in sorted(data.items()):
        for prop in sorted((VARIANTS | JAPANESE_VARIANTS) & props.keys()):
            for value in props[prop].split():
                target = int(value.split("<")[0][2:], 16)
                if code != target and (code in base or target in base):
                    variants.append((code, target, prop))
    covered = base | {node for code, target, _ in variants for node in (code, target)}
    aliases = defaultdict(set)
    for code, target, _ in variants:
        aliases[code].add(chr(target))
        aliases[target].add(chr(code))

    order = sorted(covered, key=lambda code: (-counts.get(code, 0), code))
    for rank, code in enumerate(order, 1):
        props = data[code]
        entry = char_id(code)
        gloss = props.get("kDefinition", "")
        strokes = props.get("kTotalStrokes", "").split()
        radicals = props.get("kRSUnicode")

        search_id = db.execute("INSERT INTO entry VALUES(NULL,?,?,?,?,?,?,?,?,?,?)",
                   (entry, "character", chr(code), gloss, props.get("kMandarin", ""),
                    rank, int(code in joyo), int(strokes[0]) if strokes else None,
                    radicals, "unihan")).lastrowid
        db.execute("INSERT INTO form VALUES(?,?,?,?)", (entry, chr(code), "character", "unihan"))
        db.execute("INSERT INTO character_frequency VALUES(?,?,?)", (entry, counts.get(code, 0), "subtlex-ch"))
        rows = []
        for prop, system in READINGS.items():
            for ordinal, value in enumerate(props.get(prop, "").split()):
                if system == "korean":
                    value = value.split(":")[0]
                rows.append((system, value, ordinal, prop))

        mandarin = [
            ("kHanyuPinlu", re.findall(r"(\S+)\(\d+\)", props.get("kHanyuPinlu", ""))),
            ("kHanyuPinyin", [value for group in props.get("kHanyuPinyin", "").split()
                             for value in group.split(":", 1)[1].split(",")]),
        ]
        ordinal = len(props.get("kMandarin", "").split())
        for prop, values in mandarin:
            for value in values:
                rows.append(("mandarin", value, ordinal, prop))
                ordinal += 1
        for ordinal, value in enumerate(props.get("kJapanese", "").split()):
            # The Katakana forms in Unihan's field are the on-reading class.
            if "ァ" <= value[0] <= "ヺ":
                rows.append(("on", value, ordinal, "kJapanese"))
        db.executemany("INSERT OR IGNORE INTO reading VALUES(?,?,?,?,?,?)",
                       ((entry, system, value, order, prop, "unihan")
                        for system, value, order, prop in rows))
        insert_index(db, search_id, [chr(code)], [(system, value) for system, value, _, _ in rows],
                     gloss, [*aliases[code]])
        for prop, label in (("kFanqie", "fanqie"), ("kSBGY", "sbgy")):
            for value in props.get(prop, "").split():
                db.execute("INSERT OR IGNORE INTO historical VALUES(?,?,?,?,?)",
                           (entry, label, value, prop, "unihan"))

    db.executemany("INSERT OR IGNORE INTO variant VALUES(?,?,?,?)",
                   ((char_id(code), char_id(target), prop, "unihan-18-jp" if prop in JAPANESE_VARIANTS else "unihan")
                    for code, target, prop in variants))
    import_japanese_forms(db, variants, data, joyo)
    return covered


def import_japanese_forms(db, variants, data, joyo):
    traditional, shinjitai = defaultdict(set), defaultdict(set)
    for code, target, prop in variants:
        if prop == "kTraditionalVariant":
            traditional[code].add(target)
        elif prop == "kSimplifiedVariant":
            traditional[target].add(code)
        elif prop == "kJapaneseNewVariant":
            shinjitai[code].add(target)
        elif prop == "kJapaneseOldVariant":
            shinjitai[target].add(code)

    for code, originals in traditional.items():
        for original in originals:
            targets = shinjitai.get(original) or {original}
            for target in targets:
                if target != original:
                    evidence, source = "kJapaneseNewVariant", "unihan-18-jp"
                elif target in joyo:
                    evidence, source = "kJoyoKanji", "unihan"
                elif "kJis0" in data[target] and "kJapanese" in data[target]:
                    evidence, source = "kJis0", "unihan"
                else:
                    continue
                db.execute("INSERT INTO japanese_form VALUES(?,?,?,?,?)",
                           (char_id(code), char_id(target), char_id(original), evidence, source))


def import_phonetics(db, path, covered):
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            row = json.loads(line)
            etymology = row.get("etymology") or {}
            component = (etymology.get("phonetic") or "").strip()
            code = ord(row["character"])
            if code in covered and etymology.get("type") == "pictophonetic" and component:
                if len(component) != 1:
                    raise ValueError(f"Unexpected component: {component}")
                db.execute("INSERT INTO phonetic_component VALUES(?,?,?)", (component, char_id(code), "mmh"))


def practice_sentences():
    examples = {}
    codes = set()
    with Path(__file__).with_name("grammar-examples.tsv").open(encoding="utf-8", newline="") as stream:
        reader = csv.reader(stream, delimiter="\t")
        next(reader)
        for glyph, pinyin, *lines in reader:
            key = (glyph, pinyin)
            if key in examples or len(lines) != 4 or len(set(lines)) != 4:
                raise ValueError(f"Invalid practice set for {key}")
            for sentence in lines:
                if glyph not in sentence or not sentence.endswith(("。", "？", "！")):
                    raise ValueError(f"Missing target or punctuation: {key}, {sentence}")
                for ch in sentence:
                    if ch in "。，！？、：《》“”":
                        continue
                    if not unicodedata.name(ch, "").startswith("CJK UNIFIED IDEOGRAPH-"):
                        raise ValueError(f"Unrecognized character in {sentence}")
                    codes.add(ord(ch))
            examples[key] = lines
    return examples, codes


def grammar_list(db, examples=None):
    """Resolve reviewed lexical forms against the same CC-CEDICT edition used by the app."""
    entries, spellings, readings = [], set(), set()
    with Path(__file__).with_name("grammar.tsv").open(encoding="utf-8", newline="") as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            trad, simp, pinyin = row["traditional"], row["simplified"], row["pinyin"]
            entry = word_id(trad, simp, pinyin)
            valid = db.execute("""SELECT 1 FROM entry e JOIN reading r ON r.entry=e.id
                WHERE e.id=? AND e.glyph=? AND r.system='mandarin' AND r.value=? AND e.gloss<>''""",
                (entry, simp, pinyin)).fetchone()
            if not valid or (simp, pinyin) in readings or not row["group"]:
                raise ValueError(f"Invalid or duplicate grammar reading: {row}")
            if examples is not None:
                db.execute("INSERT INTO grammar_entry VALUES(?,?,?)", (entry, row["group"], len(entries)))
            entries.append(entry)
            readings.add((simp, pinyin))
            spellings.add(simp)
    if examples is not None and readings != examples.keys():
        raise ValueError("Practice and grammar inventory differ")
    return {"version": 1, "name": "Grammatical Particles", "entries": entries}, spellings


def import_examples(db, grammar, path):
    """Keep examples outside search. A saved sentence survives reordering and translation edits."""
    chars = {row[0] for row in db.execute("SELECT glyph FROM entry WHERE kind='character'")}
    lexicon = defaultdict(list)
    for entry, word, reading, gloss in db.execute("SELECT id,glyph,preview,gloss FROM entry WHERE kind='word'"):
        if not gloss.startswith(("variant ", "old variant ", "surname ")):
            lexicon[word, reading.lower()].append((entry, reading))
    daily = {entry for entry, in db.execute("SELECT entry FROM daily_word")}
    examples, links = {}, defaultdict(list)
    with path.open(encoding="utf-8") as stream:
        for row in csv.reader(stream, delimiter="\t", quoting=csv.QUOTE_NONE):
            sentence, pinyin, english, spans, zh, author, en, translator = row
            syllables = pinyin.split()
            if not english.strip() or not re.search("[A-Za-z]", english) or re.search("[一-鿿]", english):
                raise ValueError(f"Invalid English translation: {row}")
            if set(sentence) - chars - set("。，！？、：《》“”") or len(syllables) != sum(g in chars for g in sentence):
                raise ValueError(f"Unaligned sentence or unavailable character: {row}")
            if not all("LATIN" in unicodedata.name(c, "") for s in syllables for c in s):
                raise ValueError(f"Invalid Mandarin: {row}")
            aligned = iter(syllables)
            tokens = [next(aligned) if g in chars else "" for g in sentence]
            uid = "ex:" + hashlib.sha256(sentence.encode()).hexdigest()[:24]
            examples[sentence] = uid, tokens
            if re.fullmatch(r"hsk3-\d{5}", zh) and not any((author, en, translator)):
                source, zh = "hsk3", zh[5:]
            elif zh.isdigit() and en.isdigit() and author and translator:
                source = "tatoeba"
            elif not any((zh, author, en, translator)):
                source = "hg-practice"
            else:
                raise ValueError(f"Incomplete attribution: {row}")
            db.execute("INSERT INTO example_sentence VALUES(?,?,?,?,?,?,?,?,?)",
                       (uid, sentence, pinyin, english, source,
                        int(zh) if zh else None, author or None, int(en) if en else None, translator or None))
            for span in spans.split():
                start, length = map(int, span.split(":"))
                end = start + length
                word, reading = sentence[start:end], " ".join(tokens[start:end])
                matches = lexicon[word, reading]
                preferred = [i for i, p in matches if i in daily] or [i for i, p in matches if p == reading]
                if not matches or not 0 <= start < end <= len(sentence):
                    raise ValueError(f"Unresolved example: {word}, {reading}, {row}")
                if len(preferred) == 1:
                    entry = preferred[0]
                elif len(matches) == 1:
                    entry = matches[0][0]
                else:
                    continue
                links[entry].append((uid, start))
    for entry, word, reading in db.execute("""SELECT id,glyph,r.value FROM grammar_entry g
            JOIN entry e ON g.entry=e.id JOIN reading r ON r.entry=e.id AND r.system='mandarin'"""):
        links[entry] = []
        for line in grammar[word, reading]:
            uid, tokens = examples[line]
            offset = next((m.start() for m in re.finditer(word, line)
                           if " ".join(tokens[m.start():m.end()]) == display_pinyin(reading)), None)
            if offset is None:
                raise ValueError(f"Grammar reading mismatch: {word}, {reading}, {line}, {tokens}")
            links[entry].append((uid, offset))
    for entry, rows in links.items():
        db.executemany("INSERT INTO entry_example VALUES(?,?,?,?)",
                       ((entry, n, uid, offset) for n, (uid, offset) in enumerate(rows, 1)))
    db.execute("DELETE FROM example_sentence WHERE id NOT IN (SELECT example FROM entry_example)")
    if any(len(links[entry]) < 2 for entry in daily):
        raise ValueError("Daily words require multiple contexts")
    total = db.execute("SELECT count(*) FROM example_sentence").fetchone()[0]
    print(f"{total:,} bilingual sentences · {len(links):,} word entries with examples")


def import_daily_words(db, path, excluded):
    tags = defaultdict(dict)
    with path.open(encoding="gb18030", newline="") as stream:
        for row in csv.reader(stream, delimiter="\t", quoting=csv.QUOTE_NONE):
            if len(row) == 5 and row[0] == "@" and row[4].isdigit():
                tags[row[2]][row[3]] = int(row[4])

    # Count complete words. Exclude every form with any auxiliary or modal particle use.
    candidates = defaultdict(list)
    for entry, glyph, gloss, pinyin in db.execute("""
            SELECT e.id,e.glyph,e.gloss,r.value FROM entry e JOIN reading r ON r.entry=e.id
            WHERE e.kind='word' AND r.system='mandarin' AND length(e.glyph) BETWEEN 2 AND 4"""):
        pos = tags.get(glyph)
        if glyph in excluded or not pos or not pos.keys().isdisjoint({"u", "y"}):
            continue
        primary = max(pos, key=pos.get)
        if primary not in {"n", "v", "a", "vn", "an", "ad", "t"} or sum(pos.values()) < 700:
            continue
        if not re.fullmatch(r"[a-z:]+[1-5]( [a-z:]+[1-5])+", pinyin):
            continue
        if re.search(r"particle|marker\)|vulgar|obscene|taboo|curse word|^variant |^old form|^see |^also written|^abbr\.|^\(bound form\)", gloss, re.I):
            continue
        first = gloss.split("\n")[0]
        if 1 <= len(first) <= 90 and not re.search(r"\[|\]|^CL:|^\(onom", first):
            candidates[glyph].append((entry, sum(pos.values()), primary, "subtlex-pos"))
    unique = [rows[0] for rows in candidates.values() if len(rows) == 1]
    ranked = sorted(unique, key=lambda row: (-row[1], row[0]))
    if len(ranked) < 365:
        raise ValueError("Insufficient eligible daily words")
    db.executemany("INSERT INTO daily_word VALUES(?,?,?,?)", ranked[:1000])


def word_id(trad, simp, pinyin):
    return "zh:" + hashlib.sha256(f"{trad}\t{simp}\t{pinyin}".encode()).hexdigest()[:24]


def import_words(db, archive, covered):
    pattern = re.compile(r"^(\S+) (\S+) \[([^\]]+)\] /(.+)/$")
    rows = defaultdict(list)
    with gzip.open(archive, "rt", encoding="utf-8") as words:
        for line in words:
            if not line.strip() or line.startswith("#"):
                continue
            match = pattern.fullmatch(line.strip())
            if not match:
                raise ValueError(f"Malformed CC-CEDICT entry: {line[:120]}")
            trad, simp, pinyin, gloss = match.groups()
            rows[trad, simp, pinyin].extend(gloss.split("/"))
    for (trad, simp, pinyin), senses in sorted(rows.items()):
        entry = word_id(trad, simp, pinyin)
        # CC-CEDICT uses xx5 for unavailable readings. Keep it only in the stable word ID.
        has_reading = "xx5" not in pinyin.split()
        preview = display_pinyin(pinyin) if has_reading else ""
        gloss = re.sub(r"\[([^\[\]]+)\]", lambda m: "[" + display_pinyin(m[1]) + "]",
                       "\n".join(dict.fromkeys(senses)))
        search_id = db.execute("INSERT INTO entry VALUES(NULL,?,?,?,?,?,?,0,NULL,NULL,?)",
                   (entry, "word", simp, gloss, preview, len(simp), "cedict")).lastrowid
        for glyph, role in ((simp, "simplified"), (trad, "traditional")):
            db.execute("INSERT INTO form VALUES(?,?,?,?)", (entry, glyph, role, "cedict"))
        readings = []
        if has_reading:
            db.execute("INSERT INTO reading VALUES(?,?,?,?,?,?)",
                       (entry, "mandarin", pinyin, 0, "Pinyin", "cedict"))
            readings.append(("mandarin", pinyin))
        insert_index(db, search_id, list(dict.fromkeys([simp, trad])), readings, gloss)
        if len(simp) > 1 or len(trad) > 1:
            db.executemany("INSERT INTO compound VALUES(?,?)",
                           ((char_id(code), search_id) for code in sorted({ord(ch) for ch in simp + trad} & covered)))
    return len(rows)


def import_middle_chinese(db, archive, covered):
    with tarfile.open(archive, "r:gz") as tar:
        member = next(item for item in tar.getmembers() if item.name.endswith("/phonoML_matches.csv"))
        stream = tar.extractfile(member)
        for record in csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8")):
            glyph = record["Character"]
            if len(glyph) == 1 and ord(glyph) in covered and record["Transcription"]:
                db.execute("INSERT OR IGNORE INTO historical VALUES(?,?,?,?,?)",
                           (char_id(ord(glyph)), "baxter", record["Transcription"],
                            record["Reference"], "phono-ml"))


def matches_coda_reflex(system, coda, modern):
    if system == "cantonese":
        return modern[-2:-1] == coda and modern[-1:] in "123456"
    if system == "korean":
        codepoint = ord(modern[-1])
        return 0xAC00 <= codepoint <= 0xD7A3 and (codepoint - 0xAC00) % 28 == {"k": 1, "t": 8}[coda]
    if system == "vietnamese":
        return modern.endswith({"k": ("c", "ch"), "t": ("t",)}[coda])
    if system == "on":
        return modern.endswith({"k": ("ク", "キ"), "t": ("チ", "ツ")}[coda])
    raise ValueError(f"Unsupported coda rule: {system}")


def import_patterns(db):
    patterns = json.loads(Path(__file__).with_name("patterns.json").read_text())
    for pattern in patterns:
        system = pattern["system"]
        coda = pattern["from"].removeprefix("−")
        db.execute("INSERT INTO pattern VALUES(?,?,?,?,?)",
                   (pattern["id"], system, pattern["from"], pattern["to"], pattern["source"]))
        for contrast, examples in enumerate((pattern["examples"], pattern["contrasts"])):
            for index, (glyph, historical, reference, modern) in enumerate(examples):
                if historical.endswith(coda) == bool(contrast) or (
                    not contrast and not matches_coda_reflex(system, coda, modern)
                ):
                    raise ValueError(f"Pattern coda mismatch: {glyph} in {pattern['id']}")
                db.execute("INSERT INTO pattern_example VALUES(?,?,?,?,?,?,?,?,?)",
                           (pattern["id"], char_id(ord(glyph)), "baxter", historical, reference,
                            system, modern, contrast, index))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=ROOT / "Resources" / "Dictionary.sqlite")
    args = parser.parse_args()
    unihan = verified(SNAPSHOTS / "Unihan-17.0.0.zip", UNIHAN_HASH)
    japanese = verified(SNAPSHOTS / "Unihan-18.0.0.zip", UNIHAN_VARIANTS_HASH)
    counts = subtitle_counts(verified(SNAPSHOTS / "SUBTLEX-CH-CHR", SUBTLEX_HASH))
    word_pos = verified(SNAPSHOTS / "SUBTLEX-CH-WF_PoS", WORD_POS_HASH)
    phonetics = verified(SNAPSHOTS / "MakeMeAHanzi-dictionary.txt", PHONETIC_HASH)
    words = verified(SNAPSHOTS / "CC-CEDICT.gz", CEDICT_HASH)
    phono = verified(SNAPSHOTS / "PHONO-ML.tar.gz",
                     "c6665c769fa970fcb52cd41e926eb5c1b1ca9fe8dfc0b015260a380731ce0b4e")
    temporary = args.output.with_suffix(".building")
    temporary.unlink(missing_ok=True)
    try:
        with sqlite3.connect(temporary) as db, zipfile.ZipFile(unihan) as archive, \
             zipfile.ZipFile(japanese) as japanese_archive:
            db.executescript(Path(__file__).with_name("dictionary.sql").read_text())
            db.executemany("INSERT INTO source VALUES(?,?,?,?,?,?)", [
                ("unihan", "Unicode Unihan", "17.0.0", "Unicode License v3",
                 "https://www.unicode.org/reports/tr38/",
                 "© Unicode, Inc. Japanese kana readings: Moji Jōhō Kiban, © CITPC, used under license by Unicode."),
                ("unihan-18-jp", "Unicode Unihan · Japanese variants", "18.0.0", "Unicode License v3",
                 "https://www.unicode.org/reports/tr38/tr38-40.html",
                 "© Unicode, Inc. Japanese new and old variant mappings."),
                ("subtlex-ch", "SUBTLEX-CH", "2010", "CC BY",
                 "https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0010729",
                 "Qing Cai and Marc Brysbaert. Mandarin film and television subtitles. "
                 "Ranked by CHRCount, with ties by Unicode. Characters unseen in the corpus follow the observed characters."),
                ("hsk3", "HSK 3.0 · hsk3-vocabulary", "2026.11.7", "CC BY 4.0", "https://hanzidrill.com/open-data",
                 "Yujay. Selected example sentences and translations with realigned Mandarin Pinyin."),
                ("tatoeba", "Tatoeba", "2026-12-12", "CC BY 2.0 FR", "https://tatoeba.org/en/downloads",
                 "Tatoeba contributors. Selected sentence pairs with simplified forms and added Pinyin."),
                ("example-pinyin", "Mandarin annotations", "0.55.0", "MIT",
                 "https://github.com/mozillazg/python-pinyin",
                 "Automatic Pinyin alignment with python-pinyin, Jieba and CC-CEDICT. Readings may vary in context."),
                ("hg-practice", "HanGraph · Practice sentences", "2", "Original content", "",
                 "Constructed examples including literary and regional usage. English translations include machine translations."),
                ("subtlex-pos", "SUBTLEX-CH · Word frequency", "2010", "CC BY",
                 "https://doi.org/10.1371/journal.pone.0010729.s002",
                 "Qing Cai and Marc Brysbaert. Daily words are selected by frequency and part of speech from film subtitles."),
                ("mmh", "Make Me a Hanzi", "bddc96d4 · 2026-03-08", "LGPL 3.0 or later",
                 "https://github.com/skishore/makemeahanzi/tree/bddc96d41bef78427ed0e034e9f7e31d71fd1b92",
                 "Make Me a Hanzi contributors. HanGraph groups the phonetic assignments in dictionary.txt. "
                 "Derived from Unihan and CJKlib. Modern readings can differ within a group."),
                ("cedict", "CC-CEDICT", "2026-11-15", "CC BY-SA 4.0",
                 "https://www.mdbg.net/chinese/dictionary?page=cc-cedict",
                 "CC-CEDICT contributors, published by MDBG. Adapted to SQLite and indexed by HanGraph. "
                 "CEDICT © 1997, 1998 Paul Andrew Denisowski."),
                ("phono-ml", "PHONO-ML Database", "103cd735", "CC BY 4.0",
                 "https://doi.org/10.5281/zenodo.17349142",
                 "Alexander Delaporte and Guillaume Jacques, CRLAO. Guǎngyùn transcriptions in Baxter notation. "
                 "Subset selected and imported to SQLite by HanGraph."),
                ("cheung", "Kwan-Hin Cheung", "2016", "Bibliographic citation",
                 "https://www.cuhk.edu.hk/ics/clrc/yue/25_cheung_kwan_hin.pdf",
                 "From Ping-Shang-Ou-Ru of Middle Chinese to Tones in Cantonese, pp. 361–384, §1."),
                ("heffernan", "Kevin Heffernan", "2003", "Bibliographic citation",
                 "https://twpl.library.utoronto.ca/index.php/twpl/article/view/6220",
                 "Correlating social setting and the retention of contrast in Loanword Phonology. "
                 "Toronto Working Papers in Linguistics 21, pp. 27–41, §§4.3–4.4."),
                ("kirby-alves", "James Kirby & Mark Alves", "2022", "Bibliographic citation",
                 "https://www.phonetik.uni-muenchen.de/forschung/publikationen/index.php?key=kirbyExploringStatisticalRegularities2022a&lang=en",
                 "Exploring Statistical Regularities in the Syllable Canon of Sino-Vietnamese Loanmorph Phonology. "
                 "Vietnamese Linguistics: State of the Field, pp. 104–126, Table 17."),
                ("ito-feldman", "Chiyuki Ito & Naomi H. Feldman", "2022", "Bibliographic citation",
                 "https://doi.org/10.1111/cogs.13115",
                 "Iterated Learning Models of Language Change: A Case Study of Sino-Korean Accent. "
                 "Cognitive Science 46, e13115, §2.2, Table 2 and note 5."),
                ("ito-2014", "Chiyuki Ito", "2014", "Bibliographic citation",
                 "https://doi.org/10.11435/gengo.145.0_61",
                 "The Accent of Sino-Korean Words in South Kyengsang Korean. "
                 "Gengo Kenkyu 145, pp. 61–96, §3, Table 15."),
            ])
            examples, example_codes = practice_sentences()
            covered = import_characters(db, archive, japanese_archive, counts, example_codes)
            import_phonetics(db, phonetics, covered)
            word_count = import_words(db, words, covered)
            grammar, excluded = grammar_list(db, examples)
            import_daily_words(db, word_pos, excluded)
            import_examples(db, examples, verified(SNAPSHOTS / "examples.tsv", EXAMPLES_HASH))
            import_middle_chinese(db, phono, covered)
            import_patterns(db)
            violations = db.execute("PRAGMA foreign_key_check").fetchall()
            if violations or db.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
                raise ValueError(f"Database integrity failure: {violations[:10]}")
            db.execute("INSERT INTO lookup(lookup) VALUES('optimize')")
            db.execute("INSERT INTO lookup(lookup) VALUES('integrity-check')")
            coverage = dict(db.execute("SELECT system, count(DISTINCT entry) FROM reading "
                                       "JOIN entry ON id=entry WHERE kind='character' GROUP BY system"))
            db.commit()
            db.execute("VACUUM")
        temporary.replace(args.output)
        if args.output.resolve() == (ROOT / "Resources" / "Dictionary.sqlite").resolve():
            args.output.with_name("Grammatical Particles.json").write_text(
                json.dumps(grammar, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"{len(covered):,} characters · {len(counts):,} observed in SUBTLEX-CH · {word_count:,} words · {coverage}")
    finally:
        temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
