"""Build the maps of the ids that are the same in every zone: messages, titles, monster moves, status icons and
auto-translate phrases.

Each map lists only the ids that differ. An id that isn't listed means the same thing to both clients, or is blank in
both. Texts are compared in English and Japanese, and an id moves only when both languages agree, so that two things
that happen to share an English name aren't mixed up.
"""

import re
import struct

from content_pack import PackError

NONE = 0xFFFF
NO_LIMIT = 0x10000
LANGUAGES = ("en", "ja")

# What the clients put in entries they don't use
PLACEHOLDER = re.compile(r"(|\.|0|#0|none|\(none\)|dummy|st\d+|(sys)?mes\d+)", re.I)
CODE = re.compile(r"\{[^}]*\}")

# Which name table an auto-translate phrase such as @C2B points at
NAME_TABLES = {
    "@A": "text/zone_names",
    "@C": "text/spell_names",
    "@J": "text/jobs",
    "@Y": "text/ability_names",
}


def is_blank(text):
    return text is None or bool(PLACEHOLDER.fullmatch(CODE.sub("", str(text)).strip()))


def same_words(a, b):
    """True if two texts differ only in control codes or spaces."""
    a, b = (" ".join(CODE.sub("", str(t)).split()) for t in (a, b))
    return a == b


def pair(today, older, substitutes=None, edited="keep"):
    """Pair today's ids with the older client's. today and older are {id: (English, Japanese)}.

    Returns ({today's id: older id or NONE}, [[id, why]]) with only the ids that differ. An id whose text was edited
    beyond recognition is kept if edited is "keep"; otherwise the older client is taken not to have it.
    """
    where = {}
    for i in sorted(older):
        if not is_blank(older[i][0]):
            where.setdefault(older[i], []).append(i)
    pairs, notes = {}, []
    for i, texts in sorted(today.items()):
        if is_blank(texts[0]):
            continue
        old = older.get(i, (None, None))
        if texts == old:
            continue
        if texts in where:
            # The nearest one, so a phrase stays in its own group
            pairs[i] = min(where[texts], key=lambda j: (abs(j - i), j))
            notes.append([i, "moved"])
        elif i in (substitutes or {}):
            pairs[i] = substitutes[i]
            notes.append([i, "substitute"])
        elif is_blank(old[0]):
            pairs[i] = NONE
            notes.append([i, "missing"])
        elif any(same_words(a, b) for a, b in zip(texts, old)):
            notes.append([i, "reworded"])
        else:
            notes.append([i, "edited"])
            if edited != "keep":
                pairs[i] = NONE
    return pairs, notes


def table(pairs, limit):
    """One table: u32 limit, u32 count, then u16 id and u16 other id for each, in ascending order."""
    pairs = {i: j for i, j in pairs.items() if i != j}
    return struct.pack("<II", limit, len(pairs)) + b"".join(
        struct.pack("<HH", i, j) for i, j in sorted(pairs.items())
    )


def read_tables(raw):
    """The tables of one map, as [(limit, {id: other id})]."""
    out, at = [], 8
    while at < len(raw):
        limit, count = struct.unpack_from("<II", raw, at)
        values = struct.unpack_from("<%dH" % (2 * count), raw, at + 8)
        out.append((limit, dict(zip(values[::2], values[1::2]))))
        at += 8 + 4 * count
    if at != len(raw):
        raise ValueError("the map is cut short")
    return out


def _section(pack, path, key):
    data = pack.load(path)
    found = (data or {}).get(key)
    if not found:
        raise PackError("%s has no %s" % (pack.root, path))
    return found


def _texts(pack, name, key):
    """A table of texts as {id: (English, Japanese)}."""
    en, ja = (_section(pack, "%s.%s.yaml" % (name, lang), key) for lang in LANGUAGES)

    def text(value):
        return value.get("name") if isinstance(value, dict) else value

    return {i: (text(v), text(ja.get(i))) for i, v in en.items()}


def _phrases(pack):
    """The auto-translate phrases as {group << 8 | phrase: (English, Japanese)}, with names filled in."""
    found = []
    for lang in LANGUAGES:
        names = {
            mark: _section(pack, "%s.%s.yaml" % (path, lang), "entries")
            for mark, path in NAME_TABLES.items()
        }
        phrases = {}
        for group, entry in _section(
            pack, "auto_translate/%s.yaml" % lang, "groups"
        ).items():
            for number, text in (entry.get("phrases") or {}).items():
                if isinstance(text, dict):  # Japanese also says how to type it
                    text = text.get("text")
                name = names.get(str(text)[:2])
                if name and re.fullmatch(r"[0-9A-Fa-f]+", str(text)[2:]):
                    # A spell and an ability can share a name, so the kind stays in front
                    value = name.get(int(text[2:], 16))
                    text = None if is_blank(value) else (text[:2], value)
                phrases[group << 8 | number] = text
        found.append(phrases)
    en, ja = found
    return {i: (v, ja.get(i)) for i, v in en.items()}


def phrase_tables(today, older):
    """Auto-translate goes both ways: ({today's: older}, {older: today's}, notes)."""
    to_older, notes = pair(today, older, edited="drop")
    to_today, _ = pair(older, today, edited="drop")
    # A phrase today's client doesn't have keeps its number if that number is unused today. Today's client shows
    # nothing for it either way, and another older client still shows the phrase.
    for i, j in list(to_today.items()):
        if j == NONE and is_blank(today.get(i, (None,))[0]):
            del to_today[i]
            to_older.pop(i, None)
    return to_older, to_today, notes


def build(older, today, substitutes):
    """The maps as {file name: tables} and what was paired as {file name: notes}."""
    maps, notes = {}, {}

    def add(name, path, key, limit=None):
        a, b = _texts(today, path, key), _texts(older, path, key)
        limit = max(b) + 1 if limit is None else limit
        chosen = substitutes.get(name, {})
        for i, j in chosen.items():
            if is_blank(b.get(j, (None,))[0]) or not is_blank(b.get(i, (None,))[0]):
                raise PackError("%s: substitute %d -> %d no longer fits" % (name, i, j))
        pairs, notes[name] = pair(a, b, chosen)
        # Past the limit, not being listed already says that the older client doesn't have it. A monster move below
        # the limit has an empty name there, which is as good as none.
        blank = 0 if name == "monster_moves.bin" else limit
        maps[name] = table(
            {i: j for i, j in pairs.items() if j != NONE or i < blank}, limit
        )

    add("battle_messages.bin", "messages/battle", "lines")
    system = _texts(older, "messages/system_log", "lines")
    used = max(i for i, texts in system.items() if not is_blank(texts[0]))
    add("system_messages.bin", "messages/system_log", "lines", used + 1)
    add("titles.bin", "text/titles", "entries")
    add("status_icons.bin", "text/status_effects", "entries")
    add("monster_moves.bin", "messages/monster_abilities", "lines")

    to_older, to_today, notes["auto_translate.bin"] = phrase_tables(
        _phrases(today), _phrases(older)
    )
    maps["auto_translate.bin"] = table(to_older, NO_LIMIT) + table(to_today, NO_LIMIT)
    return maps, notes
