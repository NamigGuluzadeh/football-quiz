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

# Member clubs of these leagues, past or present, form the core universe.
LEAGUES = {
    "Q9448": "Premier League (England)",
    "Q324867": "La Liga (Spain)",
    "Q15804": "Serie A (Italy)",
    "Q82595": "Bundesliga (Germany)",
    "Q13394": "Ligue 1 (France)",
    "Q167541": "Eredivisie (Netherlands)",
    "Q485568": "Süper Lig (Turkey)",
}

# Famous clubs outside those leagues, pinned by QID rather than resolved by
# name search. Search silently picks the wrong entity when clubs share a
# name: it resolved "S.L. Benfica" to a 2-player namesake, and
# "Corinthians" to Corinthians *Alagoano* rather than Corinthians Paulista.
# Squad sizes are recorded so a future wrong id stands out in review.
EXTRA_CLUB_QIDS = {
    "Q131499": "S.L. Benfica",                 # 739 players
    "Q128446": "FC Porto",                     # 624
    "Q75729": "Sporting CP",                   # 602
    "Q19593": "Celtic F.C.",                   # 890
    "Q19597": "Rangers F.C.",                  # 832
    "Q482764": "Al-Nassr",                     # 389
    "Q73965": "Al Hilal SFC",                  # 328
    "Q309480": "Al Ittihad FC",                # 350
    "Q16844931": "Inter Miami CF",             # 43
    "Q204357": "LA Galaxy",                    # 294
    "Q170703": "Boca Juniors",                 # 813
    "Q15799": "Club Atlético River Plate",     # 877
    "Q80955": "Santos F.C.",                   # 758
    "Q17479": "Clube de Regatas do Flamengo",  # 1036
    "Q35933": "S.C. Corinthians Paulista",     # 834
    "Q38568": "São Paulo FC",                  # 699
    "Q80964": "Sociedade Esportiva Palmeiras", # 874
    "Q29108": "FC Zenit Saint Petersburg",     # 730
    "Q172969": "FC Shakhtar Donetsk",          # 484
    "Q179075": "FC Dynamo Kyiv",               # 642
    "Q19628": "Olympiacos F.C.",               # 552
    "Q994811": "FC Red Bull Salzburg",         # 435
    "Q187528": "R.S.C. Anderlecht",            # 577
    "Q190916": "Club Brugge K.V.",             # 429
    "Q189671": "FC Basel",                     # 624
    "Q723476": "Qarabağ FK",                   # 168
    "Q218074": "Neftchi Baku PFC",             # 318
}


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


def labels_for(club_qids):
    """Current English labels for the pinned clubs, so their names match
    the ones the league query produces."""
    values = " ".join(f"wd:{q}" for q in club_qids)
    rows = sparql(f"""
        SELECT ?club ?clubLabel WHERE {{
          VALUES ?club {{ {values} }}
          ?club rdfs:label ?clubLabel FILTER(LANG(?clubLabel) = "en") .
        }}""")
    return {qid(r["club"]["value"]): r["clubLabel"]["value"] for r in rows}


def memberships(club_qids):
    """(player_qid, name, birth_date, club_qid, sitelinks) for these clubs.

    Restricted to men (P21 = male). The league queries otherwise pull in
    women's clubs such as 1. FFC Frankfurt, whose squads share nobody with
    the rest of the dataset and produce unanswerable rounds. Clubs left
    with no players drop out of the universe on their own.
    """
    values = " ".join(f"wd:{q}" for q in club_qids)
    # p:/ps: instead of truthy wdt:P54 - otherwise players whose current
    # club is ranked "preferred" (most active players) lose their history.
    rows = sparql(f"""
        SELECT ?player ?playerLabel ?birth ?club ?links WHERE {{
          VALUES ?club {{ {values} }}
          ?player p:P54/ps:P54 ?club .
          ?player wdt:P21 wd:Q6581097 .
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

    print("Adding pinned clubs...")
    extra_labels = labels_for(list(EXTRA_CLUB_QIDS))
    for q, expected in EXTRA_CLUB_QIDS.items():
        label = extra_labels.get(q)
        if label is None:
            print(f"  MISSING LABEL for {q} ({expected})", file=sys.stderr)
            label = expected
        clubs.setdefault(q, label)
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
