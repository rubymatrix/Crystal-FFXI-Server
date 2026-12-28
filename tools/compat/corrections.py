"""The hand-made pairs for entity_map.bin, one YAML file per client version in corrections/.

A correction pairs an NPC of today's client with one of the older client where the automatic matching can't. It is
tied to what both NPCs looked like when it was checked: a short hash of the name and the events of each. If either
client's data changes, the build stops there and the pair has to be checked again.

    zone, today, older   the zone and the two entity indexes
    today_hash           hash of today's NPC
    older_hash           hash of the older NPC; null if the pack the pair was entered with doesn't have that NPC
    replace: true        take the pair even if the automatic matching filled either side
    why                  what was checked
"""

import hashlib
import os

import yaml

NONE = 0xFFFF
FOLDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "corrections")


def load(version):
    """The version's corrections, or an empty list if it has none."""
    path = os.path.join(FOLDER, version + ".yaml")
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f)["entities"]


def entity_hash(names, events, index):
    """The hash of one NPC, or None if the zone's list doesn't reach it."""
    if index >= len(names):
        return None
    text = names[index] + b"|" + ",".join(map(str, events.get(index, ()))).encode()
    return hashlib.sha1(text).hexdigest()[:12]


def apply(entries, zone, pairs, today, older):
    """Put one zone's corrections into its pairs. today and older are (names, events by index).

    Returns (the corrections whose older NPC the pack doesn't have, the problems found).
    """
    unchecked, problems = [], []
    for c in entries:
        if c["zone"] != zone:
            continue
        i, j = c["today"], c["older"]
        where = "zone %d: correction %#05x -> %#05x" % (zone, i, j)
        found = entity_hash(*today, i), entity_hash(*older, j)
        wanted = c["today_hash"], c["older_hash"]
        if found != wanted or i >= len(pairs):
            problems.append(
                "%s no longer fits: hashes %s, expected %s" % (where, found, wanted)
            )
            continue
        if c.get("replace"):
            pairs[:] = [NONE if p == j else p for p in pairs]
        elif pairs[i] != NONE:
            problems.append("%s: today's NPC already has %#05x" % (where, pairs[i]))
            continue
        elif j in pairs:
            problems.append(
                "%s: the older NPC is already used by %#05x" % (where, pairs.index(j))
            )
            continue
        pairs[i] = j
        if c["older_hash"] is None:
            unchecked.append([zone, i, j])
    return unchecked, problems
