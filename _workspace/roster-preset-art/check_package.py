"""Verify the menu portrait textures and exported Godot remaps in a debug APK."""
from pathlib import Path
from zipfile import ZipFile
import hashlib
import json
import re
import sys

here = Path(__file__).resolve().parent
root = here.parents[1]
source_records = json.loads((here / "sources.json").read_text())
apk = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "build/android/ForestArena-preset-art-debug.apk"

def data_path(godot_path):
    assert godot_path.startswith("res://")
    return "assets/" + godot_path.removeprefix("res://")

def resolve_remap(archive, descriptor):
    match = re.search(rb'^path="(res://[^"]+)"', archive.read(descriptor), re.M)
    assert match, descriptor
    path = data_path(match[1].decode())
    assert archive.getinfo(path).file_size > 0, path
    return path

with ZipFile(apk) as archive:
    registry = json.loads(archive.read("assets/forest_arena/data/resource_registry.json"))
    entries = {a["id"]: a for a in registry["assets"]}
    assert len(entries) == registry["logical_asset_count"]
    approval = json.loads((root / "_workspace/character-personality-concepts/approval.json").read_text())
    assert approval["user_approved"]
    assert {row["character"] for row in source_records} == {"ja-hyun", "myo-ryung", "yu-ran"}
    for row in source_records:
        key = row["character"]
        item = entries[row["texture"]]
        assert row["sha256"] == approval["images"][key] == hashlib.sha256((root / row["source"]).read_bytes()).hexdigest()
        texture = (root / item["path"].removeprefix("res://")).read_text()
        assert 'path="res://' + row["source"] + '"' in texture
        assert "region = Rect2(" + ", ".join(map(str, row["region"])) + ")" in texture
        assert [item["width"], item["height"]] == row["region"][2:]
        assert not item["quality_dependent"]
        path = data_path(item["path"])
        if path not in archive.namelist():
            resolve_remap(archive, path + ".remap")
        resolve_remap(archive, "assets/" + row["source"] + ".import")
        print("PASS", row["texture"])
    nabi = entries["fa.ui.character.nabi.butterfly"]
    assert nabi["path"].endswith("/nabi-butterfly.png")
    resolve_remap(archive, data_path(nabi["path"]) + ".import")
    assert not any("_workspace/" in p for p in archive.namelist())
    assert archive.testzip() is None
    print("PASS", nabi["id"], "and APK integrity")
