"""Build an older client's id maps from two content packs, and compare them with the ones the server ships.

    python build_from_packs.py <older pack> <today's pack> <version> <out folder> [--jobs N]

Writes the .bin files, maps.yaml and report.json to <out folder>. report.json lists every value that differs from
res/compatibility/<version>/. The shipped files are never touched: read the report first, then copy what is wanted.

The matching rules are those of dialog_map.py, entity_map.py, entity_map_suffix.py, event_map.py, item_map.py and
cutscene_map.py. Three things are new: corrections/<version>.yaml replaces the hand edits of entity_map.bin and names the
shipped tables to keep, unnamed actors that only gained events since the older client are paired (pair_by_events), and so
are dialog lines that were only reworded in English (pair_reworded). The maps for messages, titles, monster moves, status
icons and auto-translate come from id_tables.py.

Exit code 0: built (differences are not an error). 1: nothing written but report.json, which says what is wrong.
"""

import argparse
import json
import os
import struct
import sys
from concurrent.futures import ProcessPoolExecutor

import corrections
import id_tables
import maps_yaml
from align import align
from content_pack import Pack, PackError
from cutscene_map import actors_by_event, zone_values
from entity_map_suffix import SUFFIX
from maps_yaml import ID_TABLES, MAGIC

NONE = 0xFFFF
REPORT_VERSION = 1
BUILDER_VERSION = 3  # raise it when a change to the rules changes the maps
SHIPPED = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "../../res/compatibility"
)
ZONES = 300  # the files above this are not zones; only their event numbers are kept


def map_dialog(today, older):
    """today's line -> the older line: in order, else the first line with the same text"""
    first = {}
    for j, line in enumerate(older):
        first.setdefault(line, j)
    pairs = align(today, older)
    return [first.get(s, NONE) if pairs[i] is None else pairs[i] for i, s in enumerate(today)]  # fmt: skip


def pair_reworded(pairs, today, older):
    """Pair the lines whose English changed but whose Japanese didn't. Returns the pairs added.

    today and older are (English lines, Japanese lines). The server sends one set of values for both languages, so a line
    with the same Japanese takes the same ones. Only lines between the same two unchanged lines are compared.
    """
    (lines, japanese), (older_lines, older_japanese) = today, older
    if len(japanese) != len(lines) or len(older_japanese) != len(older_lines):
        return []  # the two languages don't number their lines alike
    fixed = [(i, j) for i, j in enumerate(align(lines, older_lines)) if j is not None]
    added = []
    for (i0, j0), (i1, j1) in zip(
        [(-1, -1), *fixed], [*fixed, (len(lines), len(older_lines))]
    ):
        # An empty line says nothing about where it belongs, so make each one differ from all others.
        new = [japanese[i] or ("today", i) for i in range(i0 + 1, i1)]
        old = [older_japanese[j] or ("older", j) for j in range(j0 + 1, j1)]
        for k, m in enumerate(align(new, old) if new and old else []):
            if m is not None and pairs[i0 + 1 + k] == NONE:
                pairs[i0 + 1 + k] = j0 + 1 + m
                added.append([i0 + 1 + k, j0 + 1 + m])
    return added


def events_by_index(blocks):
    return {
        uid & 0xFFF: tuple(sorted(e for e in events if e != NONE))
        for uid, events in blocks
        if uid >> 24 == 1
    }


def map_entities(today, older):
    """Named NPCs pair on their name, unnamed ones on the events they play (24 characters is all the PS2 keeps)."""

    def keys(names, events):
        return [n[:24] or (b"", events.get(i, ())) for i, n in enumerate(names)]

    return [NONE if j is None else j for j in align(keys(*today), keys(*older))]


def pair_by_suffix(pairs, today, older):
    """Pair an older "Home Point" with today's "Home Point #1". Returns how many were added."""
    used, free, added = set(pairs), {}, 0
    for j, name in enumerate(older):
        if name and j not in used:
            free.setdefault(name[:24], []).append(j)
    for i, name in enumerate(today):
        base = SUFFIX.sub(b"", name)[:24]
        if name and pairs[i] == NONE and base != name[:24] and free.get(base):
            pairs[i] = free[base].pop(0)
            added += 1
    return added


def pair_by_events(pairs, today, older):
    """Pair unnamed actors where today's plays every event the older one does and the rest are new to the zone.

    A cutscene waits for every actor it lists, so one that only gained events must not stay unmapped. The same index
    wins, then the fewest new events, then the nearest. Returns how many were added."""
    (names, events), (older_names, older_events) = today, older
    known = set().union(*older_events.values()) if older_events else set()
    used, added = set(pairs), 0
    free = [
        i
        for i, name in enumerate(names)
        if not name and pairs[i] == NONE and events.get(i)
    ]
    for j, name in enumerate(older_names):
        wanted = set(older_events.get(j, ()))
        if name or j in used or not wanted:
            continue
        fits = [
            i
            for i in free
            if wanted <= set(events[i]) and not (set(events[i]) - wanted) & known
        ]
        if fits:
            i = min(fits, key=lambda k: (k != j, len(events[k]), abs(k - j)))
            free.remove(i)
            pairs[i] = j
            added += 1
    return added


def build_zone(zone, older, today, fixes):
    """Everything one zone adds to the maps."""
    out = {"zone": zone, "problems": [], "unchecked": [], "suffix": 0, "events": 0}
    blocks = older.events(zone)
    numbers = {e for _, events in blocks + older.extra_events(zone) for e in events} - {
        NONE
    }
    if numbers:
        out["events.bin"] = sorted(numbers)
    if zone >= ZONES or zone not in today.zones:
        return out
    lines, older_lines = today.dialog(zone), older.dialog(zone)
    if lines and older_lines:
        out["dialog_map.bin"] = map_dialog(lines, older_lines)
        out["reworded"] = pair_reworded(
            out["dialog_map.bin"],
            (lines, today.dialog(zone, "ja")),
            (older_lines, older.dialog(zone, "ja")),
        )
    a = today.names(zone), events_by_index(today.events(zone))
    b = older.names(zone), events_by_index(blocks)
    if a[0] and any(b[0]):
        pairs = map_entities(a, b)
        out["unchecked"], out["problems"] = corrections.apply(fixes, zone, pairs, a, b)
        out["suffix"] = pair_by_suffix(pairs, a[0], b[0])
        out["events"] = pair_by_events(pairs, a, b)
        out["entity_map.bin"] = pairs
        actors = actors_by_event(blocks)
        if actors:
            out["cutscene_map.bin"] = zone_values(actors)
    return out


WORKER = {}


def start_worker(older, today, fixes):
    lower_priority()
    WORKER["args"] = older, today, fixes


def run_worker(zone):
    try:
        return build_zone(zone, *WORKER["args"])
    except PackError as e:
        return {"zone": zone, "problems": [str(e)]}


def lower_priority():
    """Stay out of the way of a running map server."""
    if sys.platform == "win32":
        import ctypes

        kernel32 = ctypes.WinDLL("kernel32")  # pylint: disable=no-member
        kernel32.GetCurrentProcess.restype = ctypes.c_void_p
        kernel32.SetPriorityClass.argtypes = ctypes.c_void_p, ctypes.c_uint32
        kernel32.SetPriorityClass(kernel32.GetCurrentProcess(), 0x4000)
    else:
        os.nice(5)  # pylint: disable=no-member


def table_bytes(magic, zones):
    out = [magic, struct.pack("<I", len(zones))]
    for zone, values in sorted(zones.items()):
        out.append(struct.pack("<HI%dH" % len(values), zone, len(values), *values))
    return b"".join(out)


def items_bytes(items):
    bits = bytearray(0x2000)
    for i in items:
        bits[i >> 3] |= 1 << (i & 7)
    return MAGIC["items.bin"] + bytes(bits)


def read_table(raw):
    count = struct.unpack_from("<I", raw, 8)[0]
    off, zones = 12, {}
    for _ in range(count):
        zone, n = struct.unpack_from("<HI", raw, off)
        zones[zone] = struct.unpack_from("<%dH" % n, raw, off + 6)
        off += 6 + 2 * n
    return zones


def compare(name, built):
    """How a built map differs from the shipped one: every single value, as [zone, index, shipped, built]."""
    try:
        with open(built["shipped"], "rb") as f:
            shipped = f.read()
    except OSError:
        return {"shipped": False}
    raw = built["raw"]
    result = {"shipped": True, "identical": raw == shipped}
    if name == "items.bin":
        have = [
            {i for i in range(0x10000) if data[8 + (i >> 3)] >> (i & 7) & 1}
            for data in (shipped, raw)
        ]
        result["same"] = len(have[0] & have[1])
        result["lost"] = sorted(have[0] - have[1])
        result["gained"] = sorted(have[1] - have[0])
        return result
    if name in ID_TABLES:
        a, b = id_tables.read_tables(shipped), id_tables.read_tables(raw)
        result["limits"] = [[x[0], y[0]] for x, y in zip(a, b) if x[0] != y[0]]
        result["changed"] = [
            [n, i, x[1].get(i, i), y[1].get(i, i)]
            for n, (x, y) in enumerate(zip(a, b))
            for i in sorted(set(x[1]) | set(y[1]))
            if x[1].get(i, i) != y[1].get(i, i)
        ]
        return result
    a, b = read_table(shipped), read_table(raw)
    result["zones_lost"] = sorted(set(a) - set(b))
    result["zones_gained"] = sorted(set(b) - set(a))
    if name in ("events.bin", "cutscene_map.bin"):  # lists, not tables by index
        both = sorted(set(a) & set(b))
        result["same_zones"] = sum(a[z] == b[z] for z in both)
        result["changed_zones"] = [z for z in both if a[z] != b[z]]
        if name == "events.bin":
            result["lost"] = [[z, e] for z in both for e in sorted(set(a[z]) - set(b[z]))]  # fmt: skip
            result["gained"] = [[z, e] for z in both for e in sorted(set(b[z]) - set(a[z]))]  # fmt: skip
        return result
    result.update(same=0, lost=[], gained=[], changed=[], length=[])
    for zone in sorted(set(a) & set(b)):
        x, y = a[zone], b[zone]
        if len(x) != len(y):
            result["length"].append([zone, len(x), len(y)])
        for i in range(max(len(x), len(y))):
            p = x[i] if i < len(x) else NONE
            q = y[i] if i < len(y) else NONE
            if p == q:
                result["same"] += 1
            else:
                kind = "lost" if q == NONE else "gained" if p == NONE else "changed"
                result[kind].append([zone, i, p, q])
    return result


def keep_shipped(built, keep, folder):
    """Take the tables on the keep list from the shipped maps."""
    for entry in keep:
        name = entry["map"]
        try:
            with open(os.path.join(folder, name), "rb") as f:
                raw = f.read()
        except OSError as e:
            raise PackError("can't keep the shipped %s (%s)" % (name, e)) from e
        if "zones" not in entry:
            built[name] = raw
            continue
        shipped, zones = read_table(raw), read_table(built[name])
        for zone in entry["zones"]:
            if zone not in shipped:
                raise PackError("the shipped %s has no zone %d to keep" % (name, zone))
            zones[zone] = shipped[zone]
        built[name] = table_bytes(MAGIC[name], zones)


def build(args, report):
    older, today = Pack(args.older), Pack(args.today)
    report["older_pack"], report["today_pack"] = older.summary(), today.summary()
    fixes = corrections.load(args.version)
    zones = list(older.zones)
    missing = sorted({c["zone"] for c in fixes} - (set(zones) & set(today.zones)))
    if missing:
        raise PackError(
            "corrections name zones a pack doesn't have: %s"
            % ", ".join(map(str, missing))
        )

    # The zones with the most text first, so that no worker is left alone with a big one at the end.
    def size(zone):
        folder = os.path.join(args.older, "zones", older.zones[zone])
        return sum(e.stat().st_size for e in os.scandir(folder))

    zones.sort(key=size, reverse=True)
    with ProcessPoolExecutor(args.jobs, None, start_worker, (older, today, fixes)) as p:
        done = list(p.map(run_worker, zones))
    report["errors"] = [e for r in done for e in r["problems"]]
    if report["errors"]:
        return {}
    unchecked = sorted(c for r in done for c in r["unchecked"])
    report["entities"] = {
        "corrections": len(fixes),
        "corrections_without_older_npc": unchecked,
        "paired_by_suffix": sum(r["suffix"] for r in done),
        "paired_by_events": sum(r["events"] for r in done),
    }
    report["reworded"] = sorted(
        [r["zone"], *pair] for r in done for pair in r.get("reworded", [])
    )
    names = [n for n in MAGIC if n != "items.bin" and n not in ID_TABLES]
    if older.info.get("platform") != "PlayStation 2":
        names.remove("cutscene_map.bin")  # only the PS2 asks for the actors one by one
    built = {
        n: table_bytes(MAGIC[n], {r["zone"]: r[n] for r in done if n in r})
        for n in names
    }
    built["items.bin"] = items_bytes(older.items() | {NONE})  # 0xFFFF is gil
    tables, notes = id_tables.build(
        older, today, corrections.load_substitutes(args.version)
    )
    built.update((name, MAGIC[name] + raw) for name, raw in tables.items())
    report["ids"] = {
        name: {
            why: [i for i, found in entries if found == why]
            for why in sorted({found for _, found in entries})
        }
        for name, entries in notes.items()
    }
    report["kept"] = corrections.load_keep(args.version)
    keep_shipped(built, report["kept"], os.path.join(SHIPPED, args.version))
    return built


def print_report(report):
    for name, m in report["maps"].items():
        if not m["shipped"]:
            print("%-17s new, nothing shipped to compare with" % name)
        elif m["identical"]:
            print("%-17s identical" % name)
        else:
            parts = []
            for key, value in m.items():
                if key in ("shipped", "identical"):
                    continue
                count = value if isinstance(value, int) else len(value)
                if count:
                    parts.append("%s %d" % (key.replace("_", " "), count))
            print("%-17s %s" % (name, ", ".join(parts)))
    e = report["entities"]
    print(
        "entity pairs added: %d corrections, %d by suffix, %d by events"
        % (e["corrections"], e["paired_by_suffix"], e["paired_by_events"])
    )
    print("reworded dialog lines paired: %d" % len(report["reworded"]))
    for name, found in report["ids"].items():
        print("%s: %s" % (name, ", ".join("%d %s" % (len(i), w) for w, i in found.items())))  # fmt: skip
    for k in report["kept"]:
        zones = ", ".join(map(str, k.get("zones", ["all of it"])))
        print("kept from the shipped %s: %s" % (k["map"], zones))
    if e["corrections_without_older_npc"]:
        print(
            "note: %d corrections point at NPCs the older pack doesn't have"
            % len(e["corrections_without_older_npc"])
        )


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("older", help="the older client's content pack")
    parser.add_argument("today", help="today's client's content pack")
    parser.add_argument("version", help="the client version, such as 20100904_2")
    parser.add_argument("out", help="a folder for the new maps and report.json")
    parser.add_argument("--jobs", type=int, default=4, help="processes (default 4)")
    args = parser.parse_args()
    shipped = os.path.realpath(SHIPPED)
    out = os.path.realpath(args.out)
    if os.path.normcase(out + os.sep).startswith(os.path.normcase(shipped + os.sep)):
        parser.error("the out folder can't be inside res/compatibility")
    os.makedirs(out, exist_ok=True)
    # never leave an older run's files behind
    for name in [*MAGIC, "maps.yaml", "report.json"]:
        if os.path.exists(os.path.join(out, name)):
            os.remove(os.path.join(out, name))

    report = {
        "report_version": REPORT_VERSION,
        "client_version": args.version,
        "status": "failed",
        "errors": [],
    }
    try:
        built = build(args, report)
    except PackError as e:
        built, report["errors"] = {}, [str(e)]
    if not report["errors"]:
        report["status"] = "built"
        report["maps"] = {}
        for name, raw in built.items():
            with open(os.path.join(out, name), "wb") as f:
                f.write(raw)
            path = os.path.join(shipped, args.version, name)
            report["maps"][name] = compare(name, {"raw": raw, "shipped": path})
        info = {
            "client_version": args.version,
            "data_version": corrections.load_data_version(args.version)
            or report["older_pack"]["client_version"],
            "source": "Built from two content packs by build_from_packs.py %d."
            % BUILDER_VERSION,
            "packs": {"older": report["older_pack"], "today": report["today_pack"]},
        }
        maps_yaml.write(out, info, built)
    with open(os.path.join(out, "report.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, indent=1)
    if report["errors"]:
        print("\n".join("error: " + e for e in report["errors"]), file=sys.stderr)
        return 1
    print_report(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
