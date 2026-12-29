"""Check the two portraits and, optionally, their compiled files in a debug APK."""
import hashlib
import json
import re
import sys
from pathlib import Path
from zipfile import ZipFile

from PIL import Image

here = Path(__file__).resolve().parent
root = here.parents[1]
registry = Path("forest_arena/data/resource_registry.json")
catalog = json.loads((root / registry).read_text())
assets = {a["id"]: a for a in catalog["assets"]}
rows = json.loads((here / "sources.json").read_text())
assert {row["id"] for row in rows} == {"fa.ui.character.myo-ryung.skip", "fa.ui.character.yu-ran.folded"}

for row in rows:
    assert row["retired"] not in assets
    item = assets[row["id"]]
    png = root / row["source"]
    assert hashlib.sha256(png.read_bytes()).hexdigest() == row["sha256"]
    assert "mipmaps/generate=true" in png.with_suffix(".png.import").read_text()
    tres = (root / item["path"].removeprefix("res://")).read_text()
    assert f'path="res://{row["source"]}"' in tres
    w, h = row["dimensions"]
    extra = row["atlas_margin_bottom"]
    assert f"region = Rect2(0, 0, {w}, {h})" in tres
    assert f"margin = Rect2(0, 0, 0, {extra})" in tres
    assert (item["width"], item["height"]) == (w, h + extra)
    with Image.open(png) as im:
        assert im.mode == "RGBA" and im.size == (w, h)
        box = im.getchannel("A").point(lambda a: 255 if a >= 10 else 0).getbbox()
        assert list(box) == row["alpha_bounds_at_10"]
        assert 0 < box[0] < box[2] < w and 0 < box[1] < box[3] < h
        feet = (h + extra - box[3]) * 372 / (h + extra)
        assert 5 < feet < 7 and round(feet, 2) == row["feet_clearance_at_372"]
    print(row["id"], "OK", round(feet, 2), "px")


def check_target(archive, name):
    path = re.search(rb'^path="res://([^"]+)"', archive.read(name), re.M)
    assert path, name
    assert archive.getinfo("assets/" + path[1].decode()).file_size > 0


if len(sys.argv) > 1:
    with ZipFile(sys.argv[1]) as apk:
        assert json.loads(apk.read("assets/" + str(registry))) == catalog
        for row in rows:
            res = assets[row["id"]]["path"].replace("res://", "assets/")
            if res not in apk.namelist():
                check_target(apk, res + ".remap")
            check_target(apk, "assets/" + row["source"] + ".import")
        for token in ("myo-ryung-guard.", "yu-ran-tracker.", "_workspace/"):
            assert not any(token in p for p in apk.namelist()), token
        assert apk.testzip() is None
        print("APK includes the selected portraits and excludes the retired variants.")
