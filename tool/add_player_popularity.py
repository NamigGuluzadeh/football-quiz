#!/usr/bin/env python3
"""Add a "pop" (Wikidata sitelink count) field to every player in
assets/data/players.json. Used to reveal the most famous answer and to
rank autocomplete suggestions.
"""
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

SPARQL_URL = "https://query.wikidata.org/sparql"
USER_AGENT = "football-quiz-import/0.1 (contact: nquluzade95@gmail.com)"
BATCH = 400

path = Path(__file__).resolve().parent.parent / "assets" / "data" / "players.json"
data = json.loads(path.read_text())

qids = [p["id"] for p in data["players"]]
pops = {}
for i in range(0, len(qids), BATCH):
    values = " ".join(f"wd:{q}" for q in qids[i:i + BATCH])
    query = f"""
        SELECT ?p ?links WHERE {{
          VALUES ?p {{ {values} }}
          ?p wikibase:sitelinks ?links .
        }}"""
    req = urllib.request.Request(
        SPARQL_URL,
        data=urllib.parse.urlencode({"query": query}).encode(),
        headers={"Accept": "application/sparql-results+json",
                 "User-Agent": USER_AGENT},
    )
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                for r in json.load(resp)["results"]["bindings"]:
                    qid = r["p"]["value"].rsplit("/", 1)[-1]
                    pops[qid] = int(r["links"]["value"])
            break
        except Exception as e:  # noqa: BLE001
            print(f"  retry ({e})", file=sys.stderr)
            time.sleep(5 * (attempt + 1))
    print(f"  {min(i + BATCH, len(qids))}/{len(qids)}")
    time.sleep(0.3)

for p in data["players"]:
    p["pop"] = pops.get(p["id"], 0)

path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
top = sorted(data["players"], key=lambda p: -p["pop"])[:10]
print("most famous:", [(p["name"], p["pop"]) for p in top])
