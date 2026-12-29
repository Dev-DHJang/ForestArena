#!/bin/sh
# Usage: ./scripts/export-firebase-android.sh /external/google-services.json https://api.example.org
set -eu
if [ "$#" -ne 2 ]; then
    echo "Usage: $0 /external/google-services.json https://api.example.org" >&2
    exit 2
fi
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
FOREST_ARENA_FIREBASE_CONFIG=$(python3 - "$1" "$ROOT" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1]).resolve(strict=True)
if not path.is_file() or Path(sys.argv[2]) in path.parents:
    sys.exit("프로젝트 폴더 밖의 Android google-services.json 파일을 지정하세요.")
print(path)
PY
)
export FOREST_ARENA_FIREBASE_CONFIG
export FOREST_ARENA_CLOUD_API="${2%/}"
export FOREST_ARENA_ANDROID_PRESET="Android Debug"
export FOREST_ARENA_APK_PATH="build/android/ForestArena-firebase.apk"
exec "$ROOT/scripts/export-debug-android.sh"
