#!/usr/bin/env python3
"""Generate assets/data/players.json from Wikidata.

Builds the club universe from the current members of the big football
leagues plus a curated list of classic clubs, then fetches every player
(P54 "member of sports team") of those clubs together with their birth
date. Players keep only the clubs that are inside the universe.

Usage:
    python3 tool/fetch_players.py [--min-birth-year 1970] [--min-clubs 1]
"""
import argparse
import json
import sys
import time
import urllib.parse
import urllib.request
from collections import defaultdict
from pathlib import Path

SPARQL_URL = "https://query.wikidata.org/sparql"
SEARCH_URL = "https://www.wikidata.org/w/api.php"
USER_AGENT = "football-quiz-import/0.1 (contact: nquluzade95@gmail.com)"

# Current-season member clubs of these leagues form the core universe.
LEAGUES = {
    "Q9448": "Premier League (England)",
    "Q324867": "La Liga (Spain)",
    "Q15804": "Serie A (Italy)",
    "Q82595": "Bundesliga (Germany)",
    "Q13394": "Ligue 1 (France)",
}

# Famous clubs outside the top-5 leagues, resolved by name search.
EXTRA_CLUBS = [
    "AFC Ajax", "PSV Eindhoven", "Feyenoord",
    "FC Porto", "S.L. Benfica", "Sporting CP",
    "Celtic F.C.", "Rangers F.C.",
    "Galatasaray S.K.", "Fenerbahçe S.K.", "Beşiktaş J.K.",
    "Al-Nassr FC", "Al-Hilal SFC", "Al-Ittihad Club",
    "Inter Miami", "LA Galaxy",
    "Boca Juniors", "River Plate",
    "Santos FC", "Flamengo", "Corinthians", "São Paulo FC", "Palmeiras",
    "FC Zenit Saint Petersburg", "FC Shakhtar Donetsk", "FC Dynamo Kyiv",
    "Olympiacos F.C.", "FC Red Bull Salzburg",
    "R.S.C. Anderlecht", "Club Brugge KV", "FC Basel",
    "Qarabağ FK", "Neftçi PFK",
]


def sparql(query, retries=5):
    data = urllib.parse.urlencode({"query": query}).encode()
    req = urllib.request.Request(
        SPARQL_URL,
        data=data,
        headers={
            "Accept": "application/sparql-results+json",
            "User-Agent": USER_AGENT,
        },
    )
    for attempt in range(retries):
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                return json.load(resp)["results"]["bindings"]
        except Exception as e:  # noqa: BLE001 - retry any transient failure
            wait = 5 * (attempt + 1)
            print(f"  retry in {wait}s ({e})", file=sys.stderr)
            time.sleep(wait)
    raise RuntimeError("SPARQL query failed after retries")


def qid(uri):
    return uri.rsplit("/", 1)[-1]


def league_clubs():
    """Clubs that are or ever were members of the configured leagues.

    Uses full statements (p:/ps:) instead of truthy wdt: because a club
    whose current league is marked "preferred" would otherwise hide its
    history - and past members (relegated classics) are welcome anyway.
    Humans also carry P118, so they are excluded explicitly.
    """
    leagues = " ".join(f"wd:{q}" for q in LEAGUES)
    rows = sparql(f"""
        SELECT DISTINCT ?club ?clubLabel WHERE {{
          VALUES ?league {{ {leagues} }}
          ?club p:P118/ps:P118 ?league .
          MINUS {{ ?club wdt:P31 wd:Q5 }}
          ?club rdfs:label ?clubLabel FILTER(LANG(?clubLabel) = "en") .
        }}""")
    return {qid(r["club"]["value"]): r["clubLabel"]["value"] for r in rows}


def search_club(name):
    """Resolve a club name to (qid, label) via entity search."""
    params = urllib.parse.urlencode({
        "action": "wbsearchentities", "search": name, "language": "en",
        "type": "item", "format": "json", "limit": 5,
    })
    req = urllib.request.Request(
        f"{SEARCH_URL}?{params}", headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=60) as resp:
        results = json.load(resp).get("search", [])
    for r in results:
        desc = (r.get("description") or "").lower()
        if "football club" in desc or "association football" in desc \
                or "sports club" in desc or "soccer" in desc:
            return r["id"], r["label"]
    return None


def memberships(club_qids):
    """(player_qid, name, birth_date, club_qid) rows for a chunk of clubs."""
    values = " ".join(f"wd:{q}" for q in club_qids)
    # p:/ps: instead of truthy wdt:P54 - otherwise players whose current
    # club is ranked "preferred" (most active players) lose their history.
    rows = sparql(f"""
        SELECT ?player ?playerLabel ?birth ?club ?links WHERE {{
          VALUES ?club {{ {values} }}
          ?player p:P54/ps:P54 ?club .
          ?player wdt:P569 ?birth .
          ?player wikibase:sitelinks ?links .
          ?player rdfs:label ?playerLabel FILTER(LANG(?playerLabel) = "en") .
        }}""")
    out = []
    for r in rows:
        out.append((
            qid(r["player"]["value"]),
            r["playerLabel"]["value"],
            r["birth"]["value"][:10],
            qid(r["club"]["value"]),
            int(r["links"]["value"]),
        ))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-birth-year", type=int, default=1970)
    ap.add_argument("--min-clubs", type=int, default=1,
                    help="keep players with at least this many clubs "
                         "inside the universe")
    ap.add_argument("--out", default=str(
        Path(__file__).resolve().parent.parent
        / "assets" / "data" / "players.json"))
    args = ap.parse_args()

    print("Fetching league clubs...")
    clubs = league_clubs()
    print(f"  {len(clubs)} clubs from {len(LEAGUES)} leagues")

    print("Resolving extra clubs...")
    for name in EXTRA_CLUBS:
        hit = search_club(name)
        if hit:
            clubs.setdefault(hit[0], hit[1])
        else:
            print(f"  NOT FOUND: {name}", file=sys.stderr)
        time.sleep(0.3)
    print(f"  universe: {len(clubs)} clubs")

    players = {}
    player_clubs = defaultdict(set)
    club_ids = sorted(clubs)
    chunk = 8
    for i in range(0, len(club_ids), chunk):
        batch = club_ids[i:i + chunk]
        rows = memberships(batch)
        for pqid, name, birth, cqid, links in rows:
            players[pqid] = (name, birth, links)
            player_clubs[pqid].add(cqid)
        print(f"  [{i + len(batch)}/{len(club_ids)}] "
              f"+{len(rows)} rows, {len(players)} players total")
        time.sleep(1)

    out_players = []
    for pqid, (name, birth, links) in players.items():
        try:
            year = int(birth[:4])
        except ValueError:
            continue
        if year < args.min_birth_year:
            continue
        if len(player_clubs[pqid]) < args.min_clubs:
            continue
        if not name or name.startswith("Q"):  # unlabeled entity
            continue
        out_players.append({
            "id": pqid,
            "name": name,
            "birthDate": birth,
            "clubs": sorted(player_clubs[pqid]),
            "pop": links,
        })
    out_players.sort(key=lambda p: p["name"])

    used_clubs = {c for p in out_players for c in p["clubs"]}
    out_clubs = [{"id": c, "name": clubs[c]} for c in sorted(used_clubs)]
    out_clubs.sort(key=lambda c: c["name"])

    result = {"clubs": out_clubs, "players": out_players}
    out_path = Path(args.out)
    out_path.write_text(
        json.dumps(result, ensure_ascii=False, separators=(",", ":")))
    size_mb = out_path.stat().st_size / 1e6
    multi = sum(1 for p in out_players if len(p["clubs"]) >= 2)
    print(f"Wrote {out_path}: {len(out_clubs)} clubs, "
          f"{len(out_players)} players ({multi} with 2+ clubs), "
          f"{size_mb:.1f} MB")


if __name__ == "__main__":
    main()
