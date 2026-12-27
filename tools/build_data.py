#!/usr/bin/env python3
"""Build QuestRunner/Data/Flights.lua and Data/Transports.lua from OpenMap's data files.

Copies OpenMap's flight network (Data/Forever/FlightData.lua) into Data/Flights.lua and its boat
and zeppelin routes (Data/Forever/Places.lua) into Data/Transports.lua, reading them from the
game's AddOns folder ($WOW_DIR). OpenMap's data is MIT-licensed (see QuestRunner/NOTICE.md).

Quest, NPC, object and objective data is not built here: the addon reads it from Questie in game
(QuestRunner/Core/QuestData.lua).

  python3 tools/build_data.py            (or: make flights)
  python3 tools/build_data.py --openmap PATH

Only the standard library is used.
"""
import argparse
import pathlib
import re
import sys

from paths import ADDON, WOW_ADDONS

DATA = ADDON / "Data"
OPENMAP_FLIGHTS = WOW_ADDONS / "OpenMap" / "Data" / "Forever" / "FlightData.lua"
OPENMAP_PLACES = WOW_ADDONS / "OpenMap" / "Data" / "Forever" / "Places.lua"
# OpenMap's own faction rules for its sailings (Map/Routes.lua): zeppelins are the Horde's, the
# goblin ports neutral, every other boat the Alliance's.
NEUTRAL_SAILINGS = {"Booty Bay - Ratchet", "Steamwheedle Port - Powderfuse Port"}
# OpenMap has no Deeprun Tram ride, so it is written here: the way in from each city, as
# (continent, north, west) in game world yards. Both ends are in Alliance cities.
TRAM = ("Deeprun Tram", (0, -4840, -1330), (0, -8346, 514))  # Ironforge, Stormwind
# Nor the portal between the beach at Teldrassil's foot and the treetop. Same shape, plus the uiMapID
# that names an end (None: the nearest flight point does). Anyone can use it.
PORTAL = ("Rut'theran - Darnassus", (1, 8799, 970), None, (1, 9947, 2630), 1457)


# ---------------------------------------------------------------- Lua data parser
class LuaParser:
    """Parses the subset of Lua that OpenMap's data files are written in."""

    token_re = re.compile(r"""
        (?P<ws>\s+|--[^\n]*)
      | (?P<str>"(?:[^"\\]|\\.)*")
      | (?P<num>-?(?:\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+(?:[eE][-+]?\d+)?|0x[0-9a-fA-F]+))
      | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
      | (?P<sym>[{}\[\]=,;])
    """, re.X | re.S)

    def __init__(self, text):
        self.tokens = []
        pos = 0
        while pos < len(text):
            m = self.token_re.match(text, pos)
            if not m:
                raise ValueError(f"unexpected character at {pos}: {text[pos:pos + 20]!r}")
            pos = m.end()
            kind = m.lastgroup
            if kind != "ws":
                self.tokens.append((kind, m.group(kind)))
        self.i = 0

    def peek(self):
        return self.tokens[self.i] if self.i < len(self.tokens) else (None, None)

    def take(self, value=None):
        tok = self.peek()
        if value is not None and tok[1] != value:
            raise ValueError(f"expected {value!r}, got {tok!r}")
        self.i += 1
        return tok

    @staticmethod
    def unescape(s):
        body = s[1:-1]
        out, i = [], 0
        simple = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "a": "\a", "b": "\b", "f": "\f", "v": "\v", "\n": "\n"}
        raw = bytearray()
        while i < len(body):
            c = body[i]
            if c == "\\":
                i += 1
                c = body[i]
                if c.isdigit():
                    j = i
                    while j < len(body) and j < i + 3 and body[j].isdigit():
                        j += 1
                    raw.append(int(body[i:j]))
                    i = j
                    continue
                raw.extend(simple.get(c, c).encode("utf-8"))
            else:
                raw.extend(c.encode("utf-8"))
            i += 1
        return raw.decode("utf-8", errors="replace")

    def value(self):
        kind, v = self.peek()
        if kind == "str":
            self.take()
            return self.unescape(v)
        if kind == "num":
            self.take()
            return int(v, 16) if v.lower().startswith("0x") else (float(v) if re.search(r"[.eE]", v) else int(v))
        if kind == "name":
            self.take()
            return {"true": True, "false": False, "nil": None}[v]
        if v == "{":
            return self.table()
        raise ValueError(f"unexpected token {v!r}")

    def table(self):
        self.take("{")
        result, n = {}, 1
        while self.peek()[1] != "}":
            if self.peek()[1] == "[":
                self.take("[")
                key = self.value()
                self.take("]")
                self.take("=")
                v = self.value()
                if v is not None:
                    result[key] = v
            elif self.peek()[0] == "name" and self.tokens[self.i + 1][1] == "=":
                key = self.take()[1]
                self.take("=")
                result[key] = self.value()
            else:
                # Arrays are written positionally; `nil` marks a hole (absent key in Lua).
                v = self.value()
                if v is not None:
                    result[n] = v
                n += 1
            if self.peek()[1] in (",", ";"):
                self.take()
        self.take("}")
        return result


def as_list(t):
    """Lua array table (dict 1..n) -> Python list."""
    if t is None:
        return []
    return [t[k] for k in sorted(k for k in t if isinstance(k, int))]


# ---------------------------------------------------------------- Lua writer
def lua_str(s):
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r")
    return f'"{s}"'


def lua_num(v):
    if isinstance(v, float):
        r = round(v, 2)
        return str(int(r)) if r == int(r) else repr(r)
    return str(v)


HEADER = "-- GENERATED by tools/build_data.py from {src}. Do not edit by hand."


def build_flights(src=OPENMAP_FLIGHTS, out_dir=DATA):
    """OpenMap's flight network -> Data/Flights.lua.

    OpenMap stores node positions in the game's world axis order (as UnitPosition returns them);
    the addon works in HereBeDragons' order, so x and y are swapped here once.
    """
    src = pathlib.Path(src)
    if not src.exists():
        print(f"flights: {src} not found; keeping the existing Data/Flights.lua")
        return 1
    text = src.read_text(encoding="utf-8", errors="replace")
    start = text.index("ns.MapFlights =") + len("ns.MapFlights =")
    data = LuaParser(text[start:]).value()
    nodes, paths = data.get("nodes") or {}, as_list(data.get("paths"))

    lines = [HEADER.format(src="OpenMap's Data/Forever/FlightData.lua"),
             "-- nodes[id] = { name, continent, x, y (HereBeDragons world yards), faction (1 A, 2 H, 3 both), class|nil }",
             "-- edges = { from, to, yards, from, to, yards, ... } (directed)",
             "local _, ns = ...", "ns.Data = ns.Data or {}", "ns.Data.flights = { nodes = {}, edges = {} }",
             "do local function chunk(t)"]
    for nid in sorted(nodes):
        n = as_list(nodes[nid])
        name, cont, wx, wy, fac = n[0], n[1], n[2], n[3], n[4]
        cls = lua_str(n[5]) if len(n) > 5 and n[5] else "nil"
        lines.append(f"t[{nid}]={{{lua_str(name)},{cont},{lua_num(float(wy))},{lua_num(float(wx))},{fac},{cls}}}")
    lines.append("end chunk(ns.Data.flights.nodes) end")
    edges = []
    for p in paths:
        p = as_list(p)
        if p[0] in nodes and p[1] in nodes:
            edges += [str(p[0]), str(p[1]), str(int(p[2]))]
    lines.append("ns.Data.flights.edges = {" + ",".join(edges) + "}")
    lines.append("")
    (out_dir / "Flights.lua").write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"flights: {len(nodes)} flight points, {len(edges) // 3} routes from {src.name} -> Data/Flights.lua")
    return 0


def build_transports(src=OPENMAP_PLACES, out_dir=DATA):
    """OpenMap's boat and zeppelin legs, the Deeprun Tram and the Darnassus portal -> Data/Transports.lua.

    Reads Places.lua's `transports`: one row per direction a boat or zeppelin sails, dock to dock.
    Most routes sail both ways, but some are one-way loops (Menethil -> Southshore -> Auberdine ->
    Menethil), so every direction is a row of its own. Airships to continents the map library
    cannot place are left out. Positions are swapped into HereBeDragons' axis order, as for flights.
    """
    src = pathlib.Path(src)
    if not src.exists():
        print(f"transports: {src} not found; keeping the existing Data/Transports.lua")
        return 1
    text = src.read_text(encoding="utf-8", errors="replace")
    start = text.index("transports =") + len("transports =")
    legs = [as_list(leg) for leg in as_list(LuaParser(text[start:]).value())]
    name, a, b = TRAM
    legs += [["tram", name, *a, *b], ["tram", name, *b, *a]]
    name, a, map_a, b, map_b = PORTAL
    legs += [["portal", name, *a, *b, map_a, map_b], ["portal", name, *b, *a, map_b, map_a]]
    lines = [HEADER.format(src="OpenMap's Data/Forever/Places.lua (transports) and TRAM and PORTAL in the script"),
             "-- { kind, name, faction (1 A, 2 H, 3 both), contFrom, xFrom, yFrom, contTo, xTo, yTo, mapFrom?, mapTo? } (HereBeDragons world yards)",
             "-- mapFrom, mapTo: the uiMapID an end is named after, where the nearest flight point is the wrong name.",
             "-- One row per direction sailed: a route that sails both ways has two rows, a loop one per leg.",
             "local _, ns = ...", "ns.Data = ns.Data or {}", "ns.Data.transports = {"]
    kept = 0
    for leg in legs:
        kind, name, ca, ax, ay, cb, bx, by = leg[:8]
        if kind not in ("boat", "zeppelin", "tram", "portal") or ca not in (0, 1) or cb not in (0, 1):
            continue
        faction = 2 if kind == "zeppelin" else (3 if kind == "portal" or name in NEUTRAL_SAILINGS else 1)
        maps = "".join("," + (str(m) if m else "nil") for m in leg[8:10]) if kind == "portal" else ""
        # game order (north, west) -> HereBeDragons (x = west, y = north)
        lines.append(f"    {{{lua_str(kind)},{lua_str(name)},{faction},{ca},{lua_num(round(float(ay)))},{lua_num(round(float(ax)))},"
                     f"{cb},{lua_num(round(float(by)))},{lua_num(round(float(bx)))}{maps}}},")
        kept += 1
    lines += ["}", ""]
    (out_dir / "Transports.lua").write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"transports: {kept} boat, zeppelin, tram and portal legs from {src.name}, TRAM and PORTAL -> Data/Transports.lua")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--openmap", default=str(OPENMAP_FLIGHTS), help="path to OpenMap's FlightData.lua")
    ap.add_argument("--flights-only", action="store_true", help=argparse.SUPPRESS)  # the old spelling; same thing
    args = ap.parse_args()
    rc = build_flights(args.openmap)
    rc = build_transports() or rc
    sys.exit(rc)


if __name__ == "__main__":
    main()
