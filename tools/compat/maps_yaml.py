"""Keep res/compatibility/<version>/maps.yaml, the list of a client version's id maps, up to date.

    python maps_yaml.py <version> [--source TEXT] [--data-version VERSION]
    python maps_yaml.py --check

maps.yaml says where the maps came from and holds the size and SHA-256 of each. The map server refuses logins from a
client version whose maps don't match it, so run the first form after changing a .bin file. It keeps the source and data
version that are already there unless new ones are given.

--check changes nothing. It prints what is wrong in any version's folder and exits with 1.
"""

import argparse
import hashlib
import json
import os
import struct
import sys

import yaml
from id_tables import read_tables

FORMAT_VERSION = 1
SHIPPED = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "../../res/compatibility"
)
MAGIC = {
    "dialog_map.bin": b"PS2DLG01",
    "entity_map.bin": b"PS2ENT01",
    "events.bin": b"PS2EVT01",
    "cutscene_map.bin": b"PS2CUT01",
    "items.bin": b"PS2ITM01",
    "battle_messages.bin": b"PS2BTL01",
    "system_messages.bin": b"PS2SYS01",
    "titles.bin": b"PS2TTL01",
    "monster_moves.bin": b"PS2MOV01",
    "status_icons.bin": b"PS2ICN01",
    "auto_translate.bin": b"PS2ATR01",
}
# The maps of the ids that are the same in every zone (id_tables.py)
ID_TABLES = {
    "battle_messages.bin",
    "system_messages.bin",
    "titles.bin",
    "monster_moves.bin",
    "status_icons.bin",
    "auto_translate.bin",
}
OPTIONAL = {"cutscene_map.bin"} | ID_TABLES
HEADER = """\
# Where this client version's id maps came from, and a checksum of each. The server refuses logins from this client
# version if a map doesn't match. After changing a map, run: python tools/compat/maps_yaml.py %s
"""


def describe(name, raw):
    """The maps.yaml entry of one map."""
    if raw[:8] != MAGIC[name]:
        raise ValueError("%s doesn't start with %s" % (name, MAGIC[name].decode()))
    entry = {"size": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}
    if name == "items.bin":
        entry["items"] = sum(b.bit_count() for b in raw[8:])
    elif name in ID_TABLES:
        entry["ids"] = sum(len(ids) for _, ids in read_tables(raw))
    else:
        entry["zones"] = struct.unpack_from("<I", raw, 8)[0]
    return entry


def text(info, maps):
    """A whole maps.yaml. info holds everything but the maps, maps the bytes of each."""

    def line(key, value, indent=""):
        return "%s%s: %s\n" % (indent, key, json.dumps(value))

    out = HEADER % info["client_version"] + line("format_version", FORMAT_VERSION)
    for key in ("client_version", "data_version", "source"):
        out += line(key, info[key])
    if info.get("packs"):
        out += "packs:\n"
        for side, pack in info["packs"].items():
            out += "  %s:\n" % side
            for key, value in pack.items():
                out += line(key, value, "    ")
    out += "maps:\n"
    for name in MAGIC:
        if name in maps:
            out += "  %s:\n" % name
            for key, value in describe(name, maps[name]).items():
                out += line(key, value, "    ")
    return out


def read_maps(folder):
    maps = {}
    for name in MAGIC:
        path = os.path.join(folder, name)
        if os.path.exists(path):
            with open(path, "rb") as f:
                maps[name] = f.read()
    missing = [n for n in MAGIC if n not in maps and n not in OPTIONAL]
    if missing:
        raise ValueError("%s is missing" % ", ".join(missing))
    return maps


def read_info(folder):
    path = os.path.join(folder, "maps.yaml")
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        return yaml.safe_load(f)


def write(folder, info, maps):
    with open(
        os.path.join(folder, "maps.yaml"), "w", encoding="utf-8", newline="\n"
    ) as f:
        f.write(text(info, maps))


def check(folder, version):
    """What is wrong with one version's folder, or None."""
    try:
        info = read_info(folder)
        if info is None:
            return "maps.yaml is missing"
        if info["format_version"] != FORMAT_VERSION:
            return "maps.yaml has format version %s" % info["format_version"]
        if info["client_version"] != version:
            return "maps.yaml is for %s" % info["client_version"]
        maps = {n: describe(n, raw) for n, raw in read_maps(folder).items()}
    except (ValueError, KeyError, TypeError, struct.error, yaml.YAMLError) as e:
        return str(e)
    wrong = [n for n in MAGIC if maps.get(n) != (info.get("maps") or {}).get(n)]
    return "maps.yaml doesn't match %s" % ", ".join(wrong) if wrong else None


def check_all():
    failed = False
    for version in sorted(os.listdir(SHIPPED)):
        folder = os.path.join(SHIPPED, version)
        if os.path.isdir(folder):
            problem = check(folder, version)
            if problem:
                failed = True
                print("res/compatibility/%s: %s" % (version, problem))
    if failed:
        print("After changing a map, run: python tools/compat/maps_yaml.py <version>")
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("version", nargs="?", help="such as 20100904_2")
    parser.add_argument("--source", help="where the maps came from, in a sentence")
    parser.add_argument("--data-version", help="the client version of the game data")
    parser.add_argument("--check", action="store_true", help="only look for problems")
    args = parser.parse_args()
    if args.check:
        return check_all()
    if not args.version:
        parser.error("give a client version, or --check")

    folder = os.path.join(SHIPPED, args.version)
    if not os.path.isdir(folder):
        parser.error("there is no res/compatibility/%s" % args.version)
    info = read_info(folder) or {}
    info["client_version"] = args.version
    if args.source:
        info["source"] = args.source
        info.pop("packs", None)
    if args.data_version:
        info["data_version"] = args.data_version
    info.setdefault("data_version", args.version)
    if not info.get("source"):
        parser.error("say where the maps came from with --source")
    try:
        write(folder, info, read_maps(folder))
    except ValueError as e:
        print("error: %s" % e, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
