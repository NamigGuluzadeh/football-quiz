#!/usr/bin/env python3
"""Add a "pop" (Wikidata sitelink count) field to every club in
assets/data/players.json. Sitelinks - how many language wikis cover a
club - is a decent fame proxy used to build the Easy mode club set.
"""
import json
import urllib.parse
import urllib.request
from pathlib import Path

SPARQL_URL = "https://query.wikidata.org/sparql"
USER_AGENT = "football-quiz-import/0.1 (contact: nquluzade95@gmail.com)"

path = Path(__file__).resolve().parent.parent / "assets" / "data" / "players.json"
data = json.loads(path.read_text())

qids = [c["id"] for c in data["clubs"]]
pops = {}
for i in range(0, len(qids), 100):
    values = " ".join(f"wd:{q}" for q in qids[i:i + 100])
    query = f"""
        SELECT ?club ?links WHERE {{
          VALUES ?club {{ {values} }}
          ?club wikibase:sitelinks ?links .
        }}"""
    req = urllib.request.Request(
        SPARQL_URL,
        data=urllib.parse.urlencode({"query": query}).encode(),
        headers={"Accept": "application/sparql-results+json",
                 "User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        for r in json.load(resp)["results"]["bindings"]:
            qid = r["club"]["value"].rsplit("/", 1)[-1]
            pops[qid] = int(r["links"]["value"])

for c in data["clubs"]:
    c["pop"] = pops.get(c["id"], 0)

path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
top = sorted(data["clubs"], key=lambda c: -c["pop"])[:15]
print("top clubs:", [(c["name"], c["pop"]) for c in top])
print("wrote", path)
