#!/usr/bin/env python3
"""Find likely misspellings in Keyboard/words.txt ("teh", "becuase", "mnei") and list them in App/typos.txt.

Subtitles are full of them, and a word on the list counts as spelled right, so autocorrect leaves them alone.
Never changes words.txt: the owner picks in the app (Literówki w słowniku) which ones to correct.
A word is listed when another word one slip away is far more common and
  English: the spelling dictionary (hunspell en_US) does not know it,
  Polish:  the slip is two swapped letters (no Polish dictionary to ask, so only the safest kind).
Run after gen-words.py.  Output lines: word<TAB>p|e<TAB>likely meant
"""
import re
from collections import defaultdict

DICT = "/usr/share/hunspell/en_US"
WORDS = "Keyboard/words.txt"
OUT = "App/typos.txt"
RATIO = 1000
# real words and short forms people type on purpose
KEEP = set("tne donut mould woulda coulda shoulda musta mighta watcha whatcha hullo aight awright heigh righty nighty hunny "
           "farty thang youse amore porking blest lazer mello musica stupido "
           "atm alt mma ejj inc tka opp lil gyu fam tbh idk omg lol ngl fyi asap btw thx pls plz ppl abt cuz tho bruh".split())
FOLD = str.maketrans("ąćęłńóśźż", "acelnoszz", "'")


def fold(w):
    return w.lower().translate(FOLD)


def hunspell_words(path):
    """Every form in a hunspell dictionary; enough of the format for en_US (one-letter flags, SFX/PFX)."""
    rules = defaultdict(list)
    for line in open(path + ".aff", encoding="utf-8"):
        p = line.split()
        if len(p) >= 5 and p[0] in ("SFX", "PFX"):
            cut, add, cond = p[2].replace("0", ""), p[3].split("/")[0].replace("0", ""), p[4]
            rx = re.compile(cond + "$" if p[0] == "SFX" else "^" + cond)
            rules[p[1]].append((p[0], cut, add, rx))
    out = set()
    for line in open(path + ".dic", encoding="utf-8"):
        word, _, flags = line.strip().partition("/")
        forms = {word}
        for kind in ("SFX", "PFX"):
            for f in flags:
                for k, cut, add, rx in rules.get(f, []):
                    if k != kind:
                        continue
                    for w in list(forms if kind == "PFX" else [word]):
                        if not rx.search(w):
                            continue
                        forms.add(w[: len(w) - len(cut)] + add if k == "SFX" else add + w[len(cut):])
        out |= {fold(w) for w in forms}
    return out


def swaps(w):
    return {w[:i] + w[i + 1] + w[i] + w[i + 2:] for i in range(len(w) - 1)} - {w}


def slips(w):
    letters = "abcdefghijklmnopqrstuvwxyz"
    out = swaps(w) | {w[:i] + w[i + 1:] for i in range(len(w))}
    for i in range(len(w) + 1):
        out |= {w[:i] + c + w[i:] for c in letters}
        if i < len(w):
            out |= {w[:i] + c + w[i + 1:] for c in letters}
    return out - {w}


def main():
    rows = [line.rstrip("\n").split("\t") for line in open(WORDS, encoding="utf-8")]
    total, freq = defaultdict(int), {"p": defaultdict(float), "e": defaultdict(float)}
    for _, lang, count in rows:
        total[lang] += int(count)
    for word, lang, count in rows:
        k = fold(word)
        freq[lang][k] = max(freq[lang][k], int(count) / total[lang])
    english = hunspell_words(DICT)
    spelled = {} # the most frequent spelling for each folded form
    for word, lang, count in sorted(rows, key=lambda r: int(r[2])):
        spelled[fold(word), lang] = word
    found = []
    for row in rows:
        word, lang, count = row
        k, r = fold(word), int(row[2]) / total[lang]
        near = ()
        if len(k) >= 3 and k not in KEEP and word.islower():
            if lang == "p":
                near = swaps(k) if k not in english else ()
            elif k not in english:
                near = slips(k) if len(k) >= 5 else swaps(k)
        best = max(near, key=lambda s: freq[lang].get(s, 0), default=None)
        if best and freq[lang].get(best, 0) > RATIO * r:
            found.append((word, lang, spelled[best, lang]))
    found.sort()
    with open(OUT, "w", encoding="utf-8") as f:
        f.writelines("\t".join(row) + "\n" for row in found)
    print(len(found), "likely misspellings listed in", OUT)


if __name__ == "__main__":
    main()
