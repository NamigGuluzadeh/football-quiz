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

# Flutter emits ~8 MB of .symbols files for symbolizing stack traces during
# profiling. Nothing at runtime reads them, so they only slow the upload.
find build/web -name '*.symbols' -delete

# Netlify reads these from inside the published folder, so a drag-and-drop
# deploy gets the same routing and caching as a repo-connected build.
cat > build/web/_redirects <<'EOF'
/*  /index.html  200
EOF

cat > build/web/_headers <<'EOF'
/index.html
  Cache-Control: no-cache
/flutter_service_worker.js
  Cache-Control: no-cache
/assets/*
  Cache-Control: public, max-age=604800
EOF

echo
echo "output: build/web  ($(du -sh build/web | cut -f1))"
echo
echo "deploy it by dragging that folder onto https://app.netlify.com/drop"
echo "or, with the CLI:  npx netlify-cli deploy --prod --dir build/web"
