#!/usr/bin/env python3
"""Prepare candidates offline. Only the frozen, checked TSV is needed by build_dictionary."""
import argparse
import bz2
from collections import Counter, defaultdict
import csv
from functools import lru_cache
from pathlib import Path
import re
import sqlite3
import unicodedata

import jieba
from pypinyin import Style, lazy_pinyin, pinyin

from build_dictionary import ROOT, SNAPSHOTS, display_pinyin, practice_sentences, verified

HASHES = {
    "cmn-eng_links": "c8be84d99f774558a63abd2199cc1aee036ce53376f4b99cfec26d213a81c60f",
    "cmn_sentences_detailed": "aa78ac9fe4686e3a2b366251d5d1d4a84caa0b05b3a8a96aa4d833893b6171ed",
    "eng_sentences_detailed": "e6e5569bfd078aed816ad7670333e4241b59373014a39783a347d232e7b4d7f3",
}
PUNCTUATION = "。，！？、：《》“”"
INAPPROPRIATE = re.compile(r"\b(?:fuck\w*|shit\w*|whore\w*|bitch\w*|asshole\w*|suicid\w*|sex\w*|porn\w*|rape\w*|naked|slut\w*|cunt\w*|penis|vagina|nigg\w*)\b", re.I)


def export(folder, name):
    path = verified(folder / (name + ".tsv.bz2"), HASHES[name])
    with bz2.open(path, "rt", encoding="utf-8") as rows:
        for row in rows:
            yield row.rstrip("\n").split("\t")


def corpus(folder, db):
    links = defaultdict(list)
    for zh, en in export(folder, "cmn-eng_links"):
        links[zh].append(en)
    wanted = {i for ids in links.values() for i in ids}
    translations = {}
    for sid, _, text, owner, *_ in export(folder, "eng_sentences_detailed"):
        if sid in wanted and owner != r"\N" and 4 < len(text) <= 140 and not INAPPROPRIATE.search(text) and not re.search("[一-鿿]", text):
            translations[sid] = text, owner
    chars = {g for g, in db.execute("SELECT glyph FROM entry WHERE kind='character'")}
    # Only unambiguous simplified variant edges. Keep source IDs for both sides.
    mapping = {chr(int(a[2:], 16)): chr(int(b[2:], 16)) for a, b in db.execute("""
        SELECT entry,min(target) FROM variant WHERE property='kSimplifiedVariant'
        GROUP BY entry HAVING count(*)=1""")}
    # 著 remains 著 in 著名 and many compounds.
    mapping.pop("著", None)
    for sid, _, text, owner, *_ in export(folder, "cmn_sentences_detailed"):
        if sid not in links or owner == r"\N" or not re.fullmatch("[一-鿿，、]{3,24}[。？！]", text):
            continue
        if set(text) - chars - set(PUNCTUATION):
            continue
        english = [i for i in links[sid] if i in translations]
        if english:
            en = min(english, key=lambda i: abs(len(translations[i][0]) - len(text) * 3))
            line, author = translations[en]
            yield "".join(mapping.get(g, g) for g in text), line, (sid, owner, en, author)


def hsk(folder, db, dictionary):
    path = verified(folder / "hsk3_words.csv", "3ea9728cee8fbf14b6b103e3422da9f9da6b23737bc6d5f724f4a626f4e513fd")
    chars = {g for g, in db.execute("SELECT glyph FROM entry WHERE kind='character'")}
    with path.open(encoding="utf-8-sig", newline="") as source:
        for row in csv.DictReader(source):
            word, text, english = row["hanzi"], row["example_zh"], row["example_en"]
            if not text or not english or word not in text or row["review_flags"] or len(text) > 26:
                continue
            if set(text) - chars - set(PUNCTUATION) or re.search("[一-鿿]", english):
                continue
            numbered = re.findall(r"[a-züv:]+[1-5]", row["pinyin_numbered"].lower().replace("v", "u:"))
            reading = display_pinyin(" ".join(numbered).replace("ü", "u:"))
            if dictionary.get(word, {}).get(reading) != 1:
                continue
            yield text, english, (row["id"], "", "", ""), [(word, reading)], row["example_pinyin"]


def plain(s):
    return "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c))


@lru_cache(None)
def spellings(glyph):
    return {plain(s) for s in pinyin(glyph, style=Style.TONE, heteronym=True)[0]}


def align_pinyin(text, annotation):
    """Split the supplied word-spaced transcription only if every syllable matches its glyph."""
    marked = "".join(c for c in annotation.lower() if c.isalpha())
    unmarked = plain(marked)

    @lru_cache(None)
    def align(i, offset):
        if i == len(text):
            return [] if offset == len(marked) else None
        if text[i] in PUNCTUATION:
            rest = align(i + 1, offset)
            return [text[i]] + rest if rest is not None else None
        for reading in sorted(spellings(text[i]), key=lambda value: (-len(value), value)):
            if unmarked.startswith(reading, offset):
                end = offset + len(reading)
                rest = align(i + 1, end)
                if rest is not None:
                    return [marked[offset:end]] + rest
        return None

    return align(0, 0)


def context_readings(text, syllables):
    # Correct segmentation across a verb and a following aspect marker.
    for match in re.finditer(r"[他她你我们]得[了到过]", text):
        syllables[match.start() + 1] = "dé"
    for match in re.finditer(r"[放戴呵晃舞眯起叉吸闭急支逆]着", text):
        syllables[match.start() + 1] = "zhe"
    for match in re.finditer(r"(证明|查明|描述|说错|做错|陈述|忘|揭露|拉动)了", text):
        syllables[match.end() - 1] = "le"
    for match in re.finditer("了当时", text):
        syllables[match.start():match.start()+2] = ["le", "dāng"]
    for match in re.finditer("愿意同行", text):
        syllables[match.end()-1] = "xíng"
    for i, ch in enumerate(text):
        if ch == "一":
            syllables[i] = "yī"
        elif ch == "不" and syllables[i] == "bú":
            syllables[i] = "bù"


def tokenize(text, dictionary, overrides, annotation):
    syllables = lazy_pinyin(text, style=Style.TONE, errors=list)
    spans = []
    for word, start, end in jieba.tokenize(text, HMM=False):
        if word in PUNCTUATION:
            continue
        choices = dictionary.get(word, {})
        reading = " ".join(syllables[start:end])
        if len(word) > 1 and len(choices) == 1:
            candidate = next(iter(choices))
            if plain(reading) == plain(candidate) or len(word) > 2:
                syllables[start:end] = candidate.split()
        if word == "得":
            syllables[start] = "děi" if text[:start].endswith(("我","你","他","她","们","还","就","总")) else "de"
        if word == "地" and start and text[start-1] not in "土大田当本各异平山空耕之" and text[start+1] not in PUNCTUATION:
            syllables[start] = "de"
        if word == "过" and start and text[start-1] not in "超难经走通路渡" and text[start+1] not in "年节河桥街来去马":
            syllables[start] = "guo"
        spans.append((start, end))
    if annotation:
        syllables = align_pinyin(text, annotation) or syllables
    context_readings(text, syllables)
    explicit = []
    for glyph, pinyin in overrides:
        matches = [m.start() for m in re.finditer(glyph, text)]
        start = next((i for i in matches if " ".join(syllables[i:i+len(glyph)]) == pinyin), matches[-1])
        syllables[start:start+len(glyph)] = pinyin.split()
        explicit.append((start, start + len(glyph)))
    matches = []
    for start, end in sorted(set(spans + explicit)):
        word = text[start:end]
        reading = " ".join(syllables[start:end])
        if dictionary.get(word, {}).get(reading) == 1:
            matches.append((start, end))
    return " ".join(s for s in syllables if s not in PUNCTUATION), matches


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path, help="folder with the Tatoeba exports and hsk3_words.csv")
    args = parser.parse_args()
    db = sqlite3.connect((ROOT / "Resources/Dictionary.sqlite").as_uri() + "?mode=ro", uri=True)
    dictionary = defaultdict(Counter)
    proper = {}
    for word, pinyin, gloss in db.execute("SELECT glyph,preview,gloss FROM entry WHERE kind='word'"):
        if len(pinyin.split()) == len(word) and pinyin.islower() and not gloss.startswith(("variant ", "old variant ", "surname ")):
            dictionary[word][pinyin] += 1
        elif len(word) > 1 and len(pinyin.split()) == len(word) and pinyin[0].isupper() and "surname" not in gloss:
            proper[word] = pinyin.lower()
    for word, reading in proper.items():
        if not dictionary[word]:
            dictionary[word][reading] = 1
    daily = {(g, p) for g, p in db.execute("SELECT glyph,preview FROM entry JOIN daily_word ON id=entry")}
    for word, reading in sorted(daily):
        dictionary[word][reading] = 1
        jieba.add_word(word)
    counts = Counter()
    with (SNAPSHOTS / "SUBTLEX-CH-WF_PoS").open(encoding="gb18030") as stream:
        for row in csv.reader(stream, delimiter="\t", quoting=csv.QUOTE_NONE):
            if len(row) == 5 and row[0] == "@" and row[4].isdigit():
                counts[row[2]] += int(row[4])
    examples, _ = practice_sentences()
    overrides = defaultdict(list)
    for (word, pinyin), lines in examples.items():
        for line in lines:
            overrides[line].append((word, display_pinyin(pinyin)))
    translations = {}
    for line in Path(__file__).with_name("practice-english.tsv").read_text().splitlines():
        sentence, english, *target = line.split("\t")
        translations[sentence] = english
        if target:
            overrides[sentence].append(tuple(target))

    def candidates():
        for line, english in translations.items():
            yield line, english, (), overrides.get(line, []), None
        yield from hsk(args.folder, db, dictionary)
        for line, english, credit in corpus(args.folder, db):
            yield line, english, credit, [], None
    records, options = {}, defaultdict(list)
    for line, english, credit, targets, annotation in candidates():
        if line in records:
            continue
        pinyin, spans = tokenize(line, dictionary, targets, annotation)
        if not re.fullmatch("[a-züāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜńňǹḿ ]+", pinyin):
            if not credit:
                raise ValueError((line, pinyin))
            continue
        records[line] = [english, pinyin, credit, []]
        for start, end in spans:
            pos = sum(ch not in PUNCTUATION for ch in line[:start])
            key = line[start:end], " ".join(pinyin.split()[pos:pos+end-start])
            score = (-28 if key in targets else 0 if credit else -7) + abs(len(line) - 10) + 4 * ("汤姆" in line or "玛丽" in line)
            options[key].append((score, line, start))
    grammar = {(word, display_pinyin(pinyin)) for word, pinyin in examples}
    for key, choices in options.items():
        word, pinyin = key
        if key in grammar:
            continue
        limit = 4 if key in daily or counts[word] >= 700 else 2 if counts[word] >= 80 else 1
        # Prefer varied contexts, falling back to the remaining distinct sentences.
        candidates_by_line = {}
        for score, line, start in sorted(choices):
            if word == "你好" and line[start+2] not in "，。？！吗":
                continue
            if word == "再见" and line[start+2] not in "，。？！了":
                continue
            candidates_by_line.setdefault(line, (score, start, set(line.replace(word, "")[:-1])))
            if len(candidates_by_line) == 50:
                break
        seen = set()
        for _ in range(min(limit, len(candidates_by_line))):
            def cost(line):
                score, _, context = candidates_by_line[line]
                return score + 24 * len(context & seen) / max(1, len(context))
            best = min(candidates_by_line, key=cost)
            _, start, context = candidates_by_line.pop(best)
            records[best][-1].append(f"{start}:{len(word)}")
            seen.update(context)
    with (args.folder / "candidates.tsv").open("w") as out:
        for line, (english, pinyin, credit, links) in records.items():
            if links or (line in translations and line in overrides):
                print(line, pinyin, english, " ".join(links), *(credit or ("",)*4), file=out, sep="\t")
    with (args.folder / "missing.tsv").open("w") as out:
        for key in sorted(daily):
            contexts = {line for _, line, _ in options[key]}
            if len(contexts) < 3:
                print(*key, len(contexts), sep="\t", file=out)
    print(len(records), "candidates,", len(options), "keys")

if __name__ == "__main__":
    main()
