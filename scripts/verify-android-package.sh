#!/bin/sh
set -eu

apk_path=${1:-build/android/ForestArena-debug.apk}
android_sdk_path=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}

if [ -z "$android_sdk_path" ]; then
	android_sdk_path="$HOME/Library/Android/sdk"
fi

if [ ! -f "$apk_path" ]; then
	echo "APK not found: $apk_path" >&2
	exit 1
fi

aapt_path=$(find "$android_sdk_path/build-tools" -type f -name aapt | sort -V | tail -n 1)
if [ -z "$aapt_path" ]; then
	echo "Android aapt not found under: $android_sdk_path/build-tools" >&2
	exit 1
fi

badging=$($aapt_path dump badging "$apk_path")

require_badging() {
	pattern=$1
	description=$2
	if ! printf '%s\n' "$badging" | grep -F "$pattern" >/dev/null; then
		echo "APK contract mismatch: $description" >&2
		exit 1
	fi
}

title_version=$(python3 - <<'PYVERSION'
from pathlib import Path
import configparser, os, re
project = dict(re.findall(r'^config/(version(?:\.demo)?)="([^"\n]+)"$', Path("project.godot").read_text(), re.M))
presets = configparser.ConfigParser(interpolation=None)
presets.read("export_presets.cfg")
name = os.environ.get("FOREST_ARENA_ANDROID_PRESET", "Android Debug")
section = next(section for section in presets.sections() if presets[section].get("name", "").strip('"') == name)
features = presets[section].get("custom_features", "").strip('"').split(",")
key = "version.demo" if "demo" in features else "version"
expected = project[key]
assert expected == presets[section + ".options"]["version/name"].strip('"'), "Title and export preset versions differ"
print(expected)
PYVERSION
)
require_badging "versionName='$title_version'" "title and APK version agreement"

require_badging "package: name='com.forestarena.welllbeing'" "package ID"
require_badging "sdkVersion:'29'" "minimum Android 10 / API 29"
require_badging "targetSdkVersion:'36'" "target API 36"
require_badging "application-label:'Forest Arena'" "application label"
require_badging "uses-feature: name='android.hardware.screen.landscape'" "landscape feature"
require_badging "uses-permission: name='android.permission.INTERNET'" "LAN WebSocket permission"
require_badging "uses-permission: name='android.permission.VIBRATE'" "combat haptic feedback permission"
require_badging "native-code: 'arm64-v8a' 'x86_64'" "arm64 device and x86_64 emulator ABIs"

if $aapt_path list "$apk_path" | grep -E '(^|/)(_workspace|docs|tests|\.agents)/|^assets/server/api/(node_modules|dist)/' >/dev/null; then
	echo "APK contains development-only documentation, tests, workspace evidence, or API build dependencies" >&2
	exit 1
fi

for data_file in resource_registry.json audio_events_v01.json character_display_layout_v01.json; do
	if ! "$aapt_path" list "$apk_path" | grep -Fx "assets/forest_arena/data/$data_file" >/dev/null; then
		echo "APK contract mismatch: missing runtime data $data_file" >&2
		exit 1
	fi
done

python3 - "$apk_path" "$(dirname "$0")/.." <<'PYCODE'
import hashlib, json, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as apk:
    names = set(apk.namelist())
    registry = json.loads(apk.read("assets/forest_arena/data/resource_registry.json"))
    title = next(asset for asset in registry["assets"] if asset["id"] == "fa.background.title.forest")
    assert set(title["variants"]) == {"high", "medium", "low"}, "타이틀 품질별 파일 등록 누락"
    for source in title["variants"].values():
        path = "assets/" + source.removeprefix("res://")
        assert path in names or path + ".import" in names, "타이틀 배경 파일 누락: " + path
    menu = [asset for asset in registry["assets"] if ".menu.v07." in asset["id"]]
    assert len(menu) == 27, "프리미엄 메뉴 자산27개 등록 누락"
    for asset in menu:
        path = "assets/" + asset["path"].removeprefix("res://")
        assert path in names or path + ".import" in names, "프리미엄 메뉴 파일 누락: " + asset["id"]
    woodland = [asset for asset in registry["assets"] if ".woodland." in asset["id"]]
    assert len(woodland) == 3, "메뉴 글꼴 또는 아이콘 등록 누락"
    for asset in woodland:
        path = "assets/" + asset["path"].removeprefix("res://")
        assert path + ".import" in names, "메뉴 글꼴 또는 아이콘 패키지 누락: " + asset["id"]
    for font_id in ["jua", "gowundodum"]:
        license_path = f"forest_arena/assets/ui/woodland/{font_id}-OFL.txt"
        with open(sys.argv[2] + "/" + license_path, "rb") as source:
            assert apk.read("assets/" + license_path) == source.read(), "글꼴 라이선스 불일치: " + font_id
    manifest = json.loads(apk.read("assets/forest_arena/assets/ui/premium-menu-v07/manifest.json"))
    font = next(asset for asset in manifest["assets"] if asset["logical_id"].startswith("fa.font."))
    license_bytes = apk.read("assets/" + font["license_path"])
    assert hashlib.sha256(license_bytes).hexdigest() == font["license_sha256"], "Noto Sans KR 라이선스 누락·변경"
print("Premium menu runtime assets and font license: PASS")
PYCODE

echo "Android APK contract verification passed."

# Keep Firebase out of every regular debug/demo export, even after a cloud build.
if "$aapt_path" dump xmltree "$apk_path" AndroidManifest.xml | grep -F 'org.godotengine.plugin.v2.ForestFirebase' >/dev/null; then
    cloud=1
else
    cloud=0
fi
if [ "$cloud" = 1 ] && [ -z "${FOREST_ARENA_FIREBASE_CONFIG:-}" ] ||
   [ "$cloud" = 0 ] && [ -n "${FOREST_ARENA_FIREBASE_CONFIG:-}" ]; then
    echo "Firebase plugin and Android build mode differ" >&2
    exit 1
fi
