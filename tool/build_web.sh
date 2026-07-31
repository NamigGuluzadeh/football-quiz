#!/usr/bin/env bash
# Builds the web app with the deployed server baked in.
#
#   tool/build_web.sh                              # uses the default below
#   tool/build_web.sh wss://my-app.fly.dev         # or point it anywhere
#
# The URL must be wss:// for a site served over HTTPS - browsers refuse a
# plaintext ws:// connection from a secure page. The data endpoint is
# derived from it (wss -> https), so both come from this one value.
set -euo pipefail

SERVER="${1:-wss://football-quiz.fly.dev}"
cd "$(dirname "$0")/.."

if [[ "$SERVER" != wss://* && "$SERVER" != ws://* ]]; then
  echo "error: SERVER must start with wss:// (or ws:// for local testing)" >&2
  exit 1
fi

echo "building web app against $SERVER"
flutter build web --release --dart-define=SERVER="$SERVER"

echo
echo "output: build/web"
echo "deploy that directory to any static host, e.g."
echo "  npx wrangler pages deploy build/web --project-name football-quiz"
