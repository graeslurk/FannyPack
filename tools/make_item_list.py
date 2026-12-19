#!/usr/bin/env python3
"""Writes ItemList.lua: the items Fanny Pack can find by a typed name.

Consumables, reagents, ammo and trade goods, and other items that stack, each
with its English name. Other languages get theirs from the game. Takes the
game's Item and ItemSparse tables as CSV, from
https://wago.tools/db2/<table>/csv?build=<build>:

    tools/make_item_list.py Item.csv ItemSparse.csv
"""

import csv
import re
import sys
from pathlib import Path

CLASSES = {"0", "5", "6", "7"}  # consumables, reagents, ammo, trade goods
STACKING = {"15"}  # miscellaneous: only what stacks
JUNK = re.compile(r"deprecated|unused|placeholder|\btest\b|\[ph\]|\(old\)|^old ", re.I)

# Some names are on several items. The lowest ID is the one players have;
# the rest are copies from seasons and tests. Except these, checked against
# the auction house.
REAL = {"lesser arcane elixir": 250342, "dark iron ore": 11370}


def rows(path):
    with open(path, encoding="utf8") as file:
        return list(csv.DictReader(file))


def main():
    classes = {row["ID"]: row["ClassID"] for row in rows(sys.argv[1])}
    by_name, names = {}, {}
    for row in rows(sys.argv[2]):
        kind, name = classes.get(row["ID"]), row["Display_lang"].strip().lower()
        if not name or JUNK.search(name):
            continue
        if kind in CLASSES or kind in STACKING and int(row["Stackable"]) > 1:
            by_name.setdefault(name, []).append(int(row["ID"]))
            names[int(row["ID"])] = row["Display_lang"].strip()
    items = {}
    for name, same in by_name.items():
        item = REAL.get(name, min(same))
        assert item in same, name
        items[item] = names[item]
    lines = [f"{item}={items[item]}" for item in sorted(items)]
    assert not any("]]" in line for line in lines)

    out = Path(__file__).resolve().parent.parent / "ItemList.lua"
    out.write_text(
        "-- The items that can be found by a typed name (ns.FindItem in\n"
        "-- Custom.lua): consumables, reagents, ammo and trade goods, with their\n"
        "-- English names. Made by tools/make_item_list.py; don't edit by hand.\n\n"
        "local _, ns = ...\n\n"
        "ns.ITEM_LIST = [[\n" + "\n".join(lines) + "\n]]\n",
        encoding="utf8", newline="\n",
    )
    print(len(items), "items")


main()
