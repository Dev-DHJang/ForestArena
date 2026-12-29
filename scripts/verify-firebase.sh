#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
if [ "${FOREST_ARENA_LOCKED_SCRIPT:-}" != "$ROOT/scripts/verify-firebase.sh" ]; then
  exec python3 tools/forest_arena/workflow.py run -- env FOREST_ARENA_LOCKED_SCRIPT="$ROOT/scripts/verify-firebase.sh" sh "$ROOT/scripts/verify-firebase.sh" "$@"
fi
export FOREST_ARENA_VERIFY_RECOVERY=0
case "${1:-}" in
  --api) export FOREST_ARENA_VERIFY_API_ONLY=1 ;;
  --recovery) export FOREST_ARENA_VERIFY_API_ONLY=0 FOREST_ARENA_VERIFY_RECOVERY=1 ;;
  "") export FOREST_ARENA_VERIFY_API_ONLY=0 ;;
  *) echo 'usage: ./scripts/verify-firebase.sh [--api | --recovery]' >&2; exit 2 ;;
esac
if [ -x /opt/homebrew/opt/openjdk@21/bin/java ]; then
  export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"
fi
export CI=1
export npm_config_cache="${npm_config_cache:-$ROOT/build/npm-cache}"
python3 tools/forest_arena/workflow.py ensure-node
npm --prefix server/api run build
cli="$ROOT/build/firebase-cli/node_modules/.bin/firebase"
if ! [ -x "$cli" ] || [ "$("$cli" --version)" != '15.15.0' ]; then
  npm install --prefix build/firebase-cli --no-audit --no-fund --ignore-scripts --save-exact firebase-tools@15.15.0
fi
if [ "$FOREST_ARENA_VERIFY_API_ONLY" = 0 ] && [ "${FOREST_ARENA_GODOT_IMPORTED:-}" != 1 ]; then
  godot --headless --path . --editor --quit
fi
run=$(mktemp -d "$ROOT/build/firebase-test.XXXXXXXX")
# Isolated ports, emulator project, logs and outbox. Never target a live database.
set -- $(python3 tools/forest_arena/workflow.py ports --count 6)
python3 - "$run" "$1" "$2" "$3" "$4" <<'PY'
from pathlib import Path
import json, sys
config = json.loads(Path('server/firebase/firebase.json').read_text())
for name, port in zip(('auth','firestore','hub','logging'),sys.argv[2:]):
    config['emulators'][name] = {'host':'127.0.0.1','port':int(port)}
run = Path(sys.argv[1])
(run/'firebase.json').write_text(json.dumps(config))
(run/'firestore.rules').write_bytes(Path('server/firebase/firestore.rules').read_bytes())
PY
export PORT="$5" FOREST_ARENA_CLOUD_PORT="$6" FOREST_ARENA_CLOUD_EMULATOR=1
export FOREST_ARENA_TEST_ROOT="$ROOT" FOREST_ARENA_CLOUD_OUTBOX_PATH="$run/outbox.json"
export FOREST_ARENA_ADVERTISED_WS_URL="ws://127.0.0.1:$6" FOREST_ARENA_API_BASE_URL="http://127.0.0.1:$5"
export FOREST_ARENA_SERVICE_TOKEN="$(node -p 'require("crypto").randomBytes(32).toString("hex")')"
export GOOGLE_CLOUD_PROJECT=demo-forest-arena
cd "$run"
echo "Firebase test logs: $run"
"$cli" emulators:exec --only auth,firestore --project "$GOOGLE_CLOUD_PROJECT" --config firebase.json \
  'node "$FOREST_ARENA_TEST_ROOT/server/api/tests/cloud_runtime.mjs"'
