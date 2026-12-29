"""Read a content pack: one client's game data as YAML, as written by the Crystal Content Explorer or tools/contentpack.

A pack holds game text, so it never goes into this repo. Every file is checked against the pack's own manifest when it
is read, so a damaged or half-copied pack stops the build instead of giving a wrong map.
"""

import hashlib
import os

import yaml

FORMAT_VERSION = 2
Loader = getattr(yaml, "CSafeLoader", yaml.SafeLoader)


class PackError(Exception):
    """The pack can't be used; the message says why."""


class Pack:
    def __init__(self, root):
        self.root = root
        info = self._parse("pack.yaml", self._read("pack.yaml"))
        if not isinstance(info, dict) or info.get("kind") != "pack":
            raise PackError("%s is not a content pack" % root)
        if info.get("format_version") != FORMAT_VERSION:
            raise PackError(
                "%s has format version %s, this tool reads %d"
                % (root, info.get("format_version"), FORMAT_VERSION)
            )
        if info.get("complete") is not True:
            raise PackError("%s is not a complete export" % root)
        raw = self._read("manifest.yaml")
        if hashlib.sha256(raw).hexdigest() != info.get("manifest_sha256"):
            raise PackError("%s: manifest.yaml doesn't match pack.yaml" % root)
        self.info = info
        self.files = {
            path: entry["sha256"]
            for path, entry in self._parse("manifest.yaml", raw)["files"].items()
        }
        self.zones = {}
        for path in self.files:
            parts = path.split("/")
            if parts[0] == "zones" and len(parts) == 3:
                self.zones[int(parts[1].split("_")[0])] = parts[1]

    def _read(self, path):
        try:
            with open(os.path.join(self.root, path), "rb") as f:
                return f.read()
        except OSError as e:
            raise PackError(
                "%s: can't read %s (%s)" % (self.root, path, e.strerror)
            ) from e

    def _parse(self, path, raw):
        try:
            return yaml.load(raw.decode("utf-8"), Loader=Loader)
        except (yaml.YAMLError, UnicodeDecodeError) as e:
            raise PackError("%s: %s is not valid YAML" % (self.root, path)) from e

    def load(self, path):
        """One file of the pack, or None if the pack has no such file."""
        if path not in self.files:
            return None
        raw = self._read(path)
        if hashlib.sha256(raw).hexdigest() != self.files[path]:
            raise PackError("%s: %s doesn't match the manifest" % (self.root, path))
        return self._parse(path, raw)

    def summary(self):
        """What a report needs to say which pack a map came from. The folder's path is left out on purpose."""
        keys = (
            "client",
            "client_version",
            "tool",
            "layout_tested",
            "manifest_sha256",
        )
        return {key: self.info.get(key) for key in keys}

    def dialog(self, zone, language="en"):
        """The zone's dialog lines by number. A missing number gets a value no other line equals."""
        data = self.load("zones/%s/messages.%s.yaml" % (self.zones[zone], language))
        lines = data and data.get("lines")
        if not lines:
            return []
        return [lines.get(i, ("missing", i)) for i in range(max(lines) + 1)]

    def names(self, zone):
        """The names of the zone's static entities by index; b"" for unnamed ones."""
        data = self.load("zones/%s/entities.yaml" % self.zones[zone])
        by = {}
        for e in (data or {}).get("entities") or []:
            if e["uid"] >> 24 == 1:
                name = e["name"]
                by[e["uid"] & 0xFFF] = b"" if name is None else str(name).encode()
        return [by.get(i, b"") for i in range(max(by) + 1)] if by else []

    def events(self, zone):
        """The zone's event file as [(UniqueNo, [event numbers])] in file order."""
        return self._blocks("zones/%s/events.yaml" % self.zones[zone])

    def extra_events(self, zone):
        """The same for the second event file a few zones have."""
        return self._blocks("zones/%s/events_2.yaml" % self.zones[zone])

    def _blocks(self, path):
        data = self.load(path)
        return [
            (b["uid"], [e["event"] for e in b.get("events") or []])
            for b in (data or {}).get("blocks") or []
        ]

    def items(self):
        """The ids of the items that have a real English name."""
        found = set()
        for path in self.files:
            if path.startswith("items/") and path.endswith(".en.yaml"):
                for item, record in (self.load(path).get("items") or {}).items():
                    if record.get("name") not in (None, "", "."):
                        found.add(item)
        return found
