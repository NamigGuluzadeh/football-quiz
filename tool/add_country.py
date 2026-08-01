#!/usr/bin/env python3
"""Add a "country" field to every club in assets/data/players.json,
derived from which top-5 league the club has been a member of (P118,
full statements). Clubs outside the top-5 leagues keep no country and
only appear in the "All countries" pool.
"""
import json
import urllib.parse
import urllib.request
from pathlib import Path

SPARQL_URL = "https://query.wikidata.org/sparql"
USER_AGENT = "football-quiz-import/0.1 (contact: nquluzade95@gmail.com)"

LEAGUE_COUNTRY = {
    "Q9448": "England",
    "Q324867": "Spain",
    "Q15804": "Italy",
    "Q82595": "Germany",
    "Q13394": "France",
    "Q167541": "Netherlands",
    "Q485568": "Turkey",
}

path = Path(__file__).resolve().parent.parent / "assets" / "data" / "players.json"
data = json.loads(path.read_text())

club_country = {}
for league, country in LEAGUE_COUNTRY.items():
    query = f"""
        SELECT DISTINCT ?club WHERE {{
          ?club p:P118/ps:P118 wd:{league} .
          MINUS {{ ?club wdt:P31 wd:Q5 }}
        }}"""
    req = urllib.request.Request(
        SPARQL_URL,
        data=urllib.parse.urlencode({"query": query}).encode(),
        headers={"Accept": "application/sparql-results+json",
                 "User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        for r in json.load(resp)["results"]["bindings"]:
            club_country.setdefault(
                r["club"]["value"].rsplit("/", 1)[-1], country)
    print(country, "done")

counts = {}
for c in data["clubs"]:
    country = club_country.get(c["id"])
    if country:
        c["country"] = country
        counts[country] = counts.get(country, 0) + 1
    else:
        c.pop("country", None)

path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
print("tagged:", counts, "| untagged:",
      sum(1 for c in data["clubs"] if "country" not in c))
