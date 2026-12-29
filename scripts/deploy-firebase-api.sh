#!/bin/sh
# Deploy only into a pre-provisioned, isolated Firebase test project.
set -eu
: "${FIREBASE_TEST_PROJECT:?set the dedicated Firebase test project ID}"
: "${API_IMAGE:?set a versioned Artifact Registry API image}"
: "${GAME_HOST:?set the TLS domain for the game VM}"
: "${DUEL_SECRET_VERSION:?set the numeric Secret Manager version}"
project=$FIREBASE_TEST_PROJECT
region=asia-northeast3
python3 - <<'PY'
import os, re
p = os.environ["FIREBASE_TEST_PROJECT"]
if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", p) or p.startswith("demo-"):
    raise SystemExit("Invalid Firebase test project")
if not re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", os.environ["GAME_HOST"]):
    raise SystemExit("Expected a DNS name without port or path")
if not re.fullmatch(r"asia-northeast3-docker\.pkg\.dev/" + re.escape(p) + r"/[a-z0-9_-]+/[a-z0-9_-]+@sha256:[0-9a-f]{64}", os.environ["API_IMAGE"]):
    raise SystemExit("Expected an immutable API image in this test project")
if not re.fullmatch("[1-9][0-9]*", os.environ["DUEL_SECRET_VERSION"]):
    raise SystemExit("Expected a fixed version of the service secret")
PY
case "${1:-}" in
  --check) echo "Cloud Run configuration valid for $project"; exit 0 ;;
  --deploy) ;;
  *) echo "Usage: $0 --check | --deploy" >&2; exit 2 ;;
esac
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cli="$root/build/firebase-cli/node_modules/.bin/firebase"
if ! [ -x "$cli" ]; then echo "Run scripts/verify-firebase.sh first." >&2; exit 1; fi
location=$(gcloud firestore databases describe --database='(default)' --project="$project" --format='value(locationId)')
[ "$location" = "$region" ] || { echo "Expected an isolated Seoul Firestore database" >&2; exit 1; }
"$cli" deploy --only firestore:rules --project "$project" --config "$root/server/firebase/firebase.json"
# Firebase ID tokens are checked in the application. No developer routes are served.
gcloud run deploy forest-arena-duel-api --project="$project" --region="$region" \
  --image="$API_IMAGE" --command=node --args=dist/src/cloud/server.js --port=8080 \
  --service-account="duel-api@$project.iam.gserviceaccount.com" \
  --set-env-vars="GOOGLE_CLOUD_PROJECT=$project,FOREST_ARENA_ADVERTISED_WS_URL=wss://$GAME_HOST" \
  --set-secrets="FOREST_ARENA_SERVICE_TOKEN=duel-service-token:$DUEL_SECRET_VERSION" \
  --min=0 --max=2 --timeout=30s --no-invoker-iam-check
