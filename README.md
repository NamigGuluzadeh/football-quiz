# Football Quiz

Two clubs. 20 seconds. Name a footballer who played for both.

Each round shows a pair of clubs; name a footballer who played for **both**
within 20 seconds.

Design: the "Football Quiz App" Claude Design mockup — Archivo, brutalist
flat surfaces, `#f3f2f2` paper / `#201e1d` ink / `#ec3013` accent, sharp
corners, hairline borders. Screens: login → home → quiz → full-time results.

## Modes

- **Solo Rush** — endless rounds, 3 lives. A correct answer scores
  10 + 2 × streak; a miss or timeout costs a life and the streak. Full time
  at 0 lives, with stats (correct / best streak / rounds / accuracy) and a
  log of every answer.
- **Pass & Play** — two players, one phone, alternating turns; 3 lives
  each, +10 per correct answer; a player out of lives is skipped. Higher
  score wins.
- **Head to Head** — online, server-authoritative rooms: create a room,
  share the 4-letter code, both players answer the same pair simultaneously
  in their own sessions. Streak scoring, 3 lives; the match ends when
  either player runs out. Room lifecycle: an unclaimed code expires after
  **10 minutes** (with a countdown in the lobby), sockets are kept alive
  with 30-second pings, and a player who drops keeps their seat for
  **45 seconds** and reconnects automatically with the seat token issued on
  create/join. The round deadline keeps running while they are away, so
  dropping out cannot stall the match.
- Difficulty: **Famous** (top-100 clubs, pairs share 8+ players), **Mixed**
  (all clubs), **Obscure** (long-tail clubs only). Optional country filter
  (England / Spain / Italy / Germany / France).

## Rules

- Names must be exact — suggestions appear while typing (most famous first)
  and the player picks the canonical name from the list (no "CR7" shortcuts).
- When two footballers share a name, the birth date shown in the suggestion
  disambiguates them.

## Run

```sh
flutter run                 # the app (pick a device)
flutter test                # game-logic tests
dart server/server.dart     # multiplayer server on ws://0.0.0.0:8790
dart tool/mp_smoke_test.dart  # end-to-end multiplayer test (server must be up)
```

The web app finds the multiplayer server on the host it was loaded from, so
playing across devices needs no configuration: run the server on one
machine and open `http://<that-machine-ip>:8123` on the others.

Native builds have no page host to infer from, so pass the server
explicitly at build time:

```sh
flutter run --dart-define=SERVER=ws://192.168.1.20:8790
```

If pub.dev downloads stall on your network (connections reset at ~96 KB),
start the resume proxy first:

```sh
python3 ~/.pub-proxy/pub_proxy.py &
export PUB_HOSTED_URL=http://localhost:8799
```

## Deploying

Two pieces: the Dart server (WebSocket + player data) and the static web
build. The server must be reachable over TLS, because a page served from
HTTPS cannot open a plaintext `ws://` connection or fetch `http://`.

**Server → Fly.io.** `Dockerfile` compiles `server/server.dart` to a
standalone executable and ships it on a slim runtime image (~100 MB); Fly
terminates TLS for both `wss://` and `https://` on the same app.

*Without a terminal:* create a deploy token in the Fly dashboard, add it to
this repo as the **`FLY_API_TOKEN`** secret, then run the **Deploy server**
workflow from the GitHub Actions tab. It creates the app on first run and
redeploys on every push that touches the server, the shared game logic or
the dataset.

*From the CLI, if you prefer:*

```sh
curl -L https://fly.io/install.sh | sh   # install flyctl, once
fly auth login                            # opens a browser
fly launch --no-deploy                    # creates the app; keep fly.toml
fly deploy --remote-only                  # builds on Fly, not on your machine
fly ips list                              # release any dedicated IPv4 ($2/mo)
```

Then check it is live — both endpoints share the one app:

```sh
curl https://<your-app>.fly.dev/version
```

> **Run exactly one machine.** Rooms live in server memory, so a second
> machine would answer a join for a code it has never seen. `fly.toml` is
> configured for one; keep it that way with `fly scale count 1` until rooms
> move to shared storage.

**Web → any static host.** Bake the deployed server URL into the build:

```sh
tool/build_web.sh wss://<your-app>.fly.dev
npx wrangler pages deploy build/web --project-name football-quiz
```

The data endpoint is derived from that same URL (`wss://` → `https://`), so
there is only one value to keep in sync.

## Player data

The dataset is generated from Wikidata and **served by the game server**, so
careers can be refreshed without shipping a new app build:

- `GET /players.json` — gzipped (0.8 MB on the wire), with an `ETag` so
  repeat loads cost a `304`, and open CORS for the web build.
- `GET /version` — the dataset's content hash and row counts.

The app fetches from the server and falls back to the copy bundled in the
build if the server is unreachable, so Solo Rush and Pass & Play keep
working offline. The server reports its dataset version when a room is
created or joined; a client holding older data is told to reload, since the
server validates answers against its own copy.

Refreshing by hand:

```sh
python3 tool/fetch_players.py && python3 tool/add_country.py
python3 tool/validate_dataset.py --baseline <previous players.json>
```

`.github/workflows/refresh-dataset.yml` does this weekly. It only commits
if `validate_dataset.py` and `flutter test` both pass — the validator holds
canary careers (Ronaldo must still have Real Madrid and Manchester United)
because a broken import can otherwise look perfectly healthy. Add the
deploy trigger for your host at the bottom of that workflow.

## Structure

- `assets/data/players.json` — 35k players / 195 clubs generated from
  Wikidata: birth dates, club sets, fame scores (sitelink counts).
- `tool/fetch_players.py` — regenerates the dataset from Wikidata;
  `add_popularity.py` / `add_country.py` / `mp_smoke_test.dart` are patch and
  test utilities.
- `lib/models.dart`, `lib/game.dart` — pure Dart core (no Flutter imports):
  data model, fame-ranked search, pair picking, solo + local games. Shared
  with the server.
- `lib/theme.dart` — design tokens, light/dark palettes, shared widgets.
- `lib/server_config.dart` — how the app resolves the multiplayer server.
- `lib/screens/` — login, home, quiz (solo/local), results, multiplayer
  lobby + game.
- `server/server.dart` — WebSocket multiplayer server (rooms, validation,
  scoring).

## Roadmap

- [ ] Deploy the multiplayer server (Cloud Run / Fly.io) + public matchmaking
- [ ] Best-of-N matches and rematch flow
- [ ] Persistent high scores
- [ ] Localization (AZ/EN)
