#!/usr/bin/env python3
"""Gate a freshly generated players.json before it goes live.

An unattended import must never publish whatever Wikidata happened to
return. The first import of this project looked healthy at 27,598 players
while Cristiano Ronaldo's only club was Al-Nassr, because Wikidata hides a
player's past clubs when the current one is ranked "preferred". Canary
careers below exist to catch exactly that class of silent breakage.

Usage:
    python3 tool/validate_dataset.py [--baseline path/to/previous.json]

Exits non-zero (and prints what failed) if the dataset is not fit to ship.
"""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATASET = ROOT / "assets" / "data" / "players.json"

MIN_PLAYERS = 25_000
MIN_CLUBS = 150
# A new import may not shrink or balloon by more than this vs the baseline.
DRIFT_LOW, DRIFT_HIGH = 0.8, 1.25

# name -> (clubs that must be present, minimum total clubs)
CANARIES = {
    "Cristiano Ronaldo": ({"Manchester United F.C.", "Real Madrid Club de Fútbol",
                           "Juventus FC", "Sporting CP"}, 5),
    "Lionel Messi": ({"FC Barcelona", "Paris Saint-Germain FC"}, 3),
    "Zlatan Ibrahimović": ({"AC Milan", "Juventus FC", "Inter Milan",
                            "FC Barcelona", "Paris Saint-Germain FC"}, 7),
    "Ángel Di María": ({"Real Madrid Club de Fútbol", "Manchester United F.C.",
                        "Paris Saint-Germain FC"}, 4),
    "Andriy Shevchenko": ({"AC Milan", "Chelsea F.C."}, 2),
}

# Difficulty floors mirrored from lib/game.dart.
FAMOUS_TOP_CLUBS, FAMOUS_MIN_COMMON = 100, 8


def fail(problems):
    print("\nDATASET REJECTED:", file=sys.stderr)
    for p in problems:
        print(f"  - {p}", file=sys.stderr)
    sys.exit(1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dataset", default=str(DATASET))
    ap.add_argument("--baseline",
                    help="previous players.json, for drift comparison")
    args = ap.parse_args()

    data = json.loads(Path(args.dataset).read_text())
    players, clubs = data["players"], data["clubs"]
    by_id = {c["id"]: c["name"] for c in clubs}
    problems = []

    print(f"{len(players)} players, {len(clubs)} clubs")

    # --- size and drift ---------------------------------------------------
    if len(players) < MIN_PLAYERS:
        problems.append(f"only {len(players)} players (floor {MIN_PLAYERS})")
    if len(clubs) < MIN_CLUBS:
        problems.append(f"only {len(clubs)} clubs (floor {MIN_CLUBS})")

    if args.baseline:
        old = json.loads(Path(args.baseline).read_text())
        ratio = len(players) / max(1, len(old["players"]))
        print(f"drift vs baseline: {ratio:.2f}x "
              f"({len(old['players'])} -> {len(players)} players)")
        if not DRIFT_LOW <= ratio <= DRIFT_HIGH:
            problems.append(
                f"player count moved {ratio:.2f}x vs baseline "
                f"(allowed {DRIFT_LOW}-{DRIFT_HIGH}x)")

    # --- referential integrity -------------------------------------------
    dangling = {c for p in players for c in p["clubs"] if c not in by_id}
    if dangling:
        problems.append(
            f"{len(dangling)} club ids referenced by players do not exist "
            f"(e.g. {sorted(dangling)[:3]})")

    missing_fields = [p.get("id") for p in players
                      if not p.get("name") or not p.get("birthDate")
                      or not p.get("clubs")]
    if missing_fields:
        problems.append(f"{len(missing_fields)} players missing name/birth/clubs "
                        f"(e.g. {missing_fields[:3]})")

    if not any(c.get("country") for c in clubs):
        problems.append("no club has a country - did add_country.py run?")
    if not any(p.get("pop") for p in players):
        problems.append("no player has a popularity score")

    # --- canary careers ---------------------------------------------------
    by_name = {}
    for p in players:
        by_name.setdefault(p["name"], []).append(p)

    for name, (required, min_clubs) in CANARIES.items():
        entries = by_name.get(name)
        if not entries:
            problems.append(f"canary missing entirely: {name}")
            continue
        # Use the entry with the fullest career (handles same-name players).
        best = max(entries, key=lambda p: len(p["clubs"]))
        names = {by_id.get(c, c) for c in best["clubs"]}
        absent = required - names
        if absent:
            problems.append(f"{name} is missing {sorted(absent)}")
        if len(best["clubs"]) < min_clubs:
            problems.append(
                f"{name} has {len(best['clubs'])} clubs, expected >= {min_clubs}")

    # --- the game must still be playable ---------------------------------
    top = sorted(clubs, key=lambda c: -c.get("pop", 0))[:FAMOUS_TOP_CLUBS]
    top_ids = [c["id"] for c in top]
    members = {cid: set() for cid in top_ids}
    for p in players:
        for cid in p["clubs"]:
            if cid in members:
                members[cid].add(p["id"])
    solvable = 0
    for i, a in enumerate(top_ids):
        for b in top_ids[i + 1:]:
            if len(members[a] & members[b]) >= FAMOUS_MIN_COMMON:
                solvable += 1
    print(f"famous-mode pairs sharing >= {FAMOUS_MIN_COMMON} players: {solvable}")
    if solvable < 200:
        problems.append(
            f"only {solvable} playable Famous pairs - Easy mode would stall")

    if problems:
        fail(problems)
    print("dataset OK")


if __name__ == "__main__":
    main()
