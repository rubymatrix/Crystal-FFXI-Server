"""Hand-checked pairs for entity_map.bin that the alignment can't find, per client version.

entity_map.py aligns named NPCs on their name and unnamed ones on the events they carry. When an event was reworked
after the older client shipped, its unnamed actors can carry different events today and stay unmapped. The older
client still lists them as actors the event needs, waits for them, and the server can't answer (actIndexFromClient
finds no index): the same stall as the Home Point note in entity_map_suffix.py.

The hints are in corrections/<version>.yaml, each checked by hand. A hint fills a slot only if today's index is
unmapped and no other index of today maps to that older index; otherwise it is skipped with a warning, so a better
alignment wins and a stale hint shows up in the build output. build_maps.sh runs this right after entity_map.py.

    python entity_map_hints.py <version> <entity_map.bin in> [<entity_map.bin out>]     (no out = preview only)
    python entity_map_hints.py --suggest <version> <entity_map.bin in>

--suggest lists unmapped older event actors whose neighbours map with the same offset onto a free index of today,
for review. It never applies them: the rule also finds wrong pairs, and a wrong pair shows today's NPC to the older
client. It reads both installs, so it needs XI_OLD (and XI_OLD_HIGH_SHIFT) as entity_map.py does.
"""

import sys

import corrections
from ffxidat import *
from entity_map import ent_id, ents, event_id, events_by_index, names_by_index, rec_size
from entity_map_suffix import read_map, write_map

NONE = 0xFFFF
IDLE_EVENT = 0xFFFE  # carried by many actors, not a scripted event


def load_hints(version):
    """The version's corrections as (zone, today's index, older index, why). Those marked replace are left out: this
    pass only fills free slots. build_from_packs.py applies them all."""
    return [
        (c["zone"], c["today"], c["older"], c["why"])
        for c in corrections.load(version)
        if not c.get("replace")
    ]


def apply_hints(zones, hints):
    """Fill the hinted slots that both sides left free. Returns the number of pairs added."""
    by_zone = dict(zones)
    added = 0
    for zone, today, old, why in hints:
        m = by_zone.get(zone)
        if m is None:
            print(
                "zone %3d: hint %#05x -> %#05x skipped, the map has no such zone"
                % (zone, today, old)
            )
            continue
        if today >= len(m):
            print(
                "zone %3d: hint %#05x -> %#05x skipped, today's list has %#05x entries"
                % (zone, today, old, len(m))
            )
            continue
        if m[today] != NONE:
            print(
                "zone %3d: hint %#05x -> %#05x skipped, already mapped to %#05x"
                % (zone, today, old, m[today])
            )
            continue
        if old in m:
            print(
                "zone %3d: hint %#05x -> %#05x skipped, %#05x is already mapped from %#05x"
                % (zone, today, old, old, m.index(old))
            )
            continue
        m[today] = old
        added += 1
        print("zone %3d: today %#05x -> older %#05x (%s)" % (zone, today, old, why))
    return added


def label(names, index):
    name = names[index] if index < len(names) else b""
    return name.decode("latin1") or "(no name)"


def suggest(zones, hints):
    """Print positional candidates for unmapped older event actors."""
    pc, older = Install(PC), Install(PS2)
    hinted = {(z, o) for z, _, o, _ in hints}
    found = 0
    for zone, m in zones:
        rb = pc.read(ent_id(zone))
        ra = older.read(old_id(ent_id(zone), zone))
        if not rb or not ra:
            continue
        today_names = names_by_index(ents(rb, 32, 28))
        old_names = names_by_index(ents(ra, *rec_size(ra)))
        today_events = events_by_index(pc.read(event_id(zone)))
        old_events = events_by_index(older.read(old_id(event_id(zone), zone)))
        reverse = {}
        for i, j in enumerate(m):
            if j != NONE:
                reverse.setdefault(j, i)
        for j, evs in sorted(old_events.items()):
            evs = tuple(e for e in evs if e != IDLE_EVENT)
            if not evs or j >= 0x400 or j in reverse:
                continue
            before, after = reverse.get(j - 1), reverse.get(j + 1)
            if before is None or after is None or after - before != 2:
                continue
            i = before + 1
            if i >= len(m) or m[i] != NONE:
                continue
            found += 1
            print(
                "zone %3d: older %#05x %-24s events %-24s -> today %#05x %-24s events %s%s"
                % (
                    zone,
                    j,
                    label(old_names, j),
                    evs,
                    i,
                    label(today_names, i),
                    today_events.get(i, ()),
                    "  [hinted]" if (zone, j) in hinted else "",
                )
            )
    print(
        "%d candidate(s); check each by hand before adding it to corrections/" % found
    )


def main():
    args = sys.argv[1:]
    if args and args[0] == "--suggest":
        if len(args) != 3:
            raise SystemExit(__doc__)
        version, src = args[1], args[2]
        suggest(read_map(src), load_hints(version))
        return

    if len(args) not in (2, 3):
        raise SystemExit(__doc__)
    version, src = args[0], args[1]
    dst = args[2] if len(args) == 3 else None

    zones = read_map(src)
    hints = load_hints(version)
    if not hints:
        print("no hints for version %s; map unchanged" % version)
    else:
        print("%d hint(s) applied" % apply_hints(zones, hints))
    if dst:
        write_map(dst, zones)
        print("wrote", dst)


if __name__ == "__main__":
    main()
