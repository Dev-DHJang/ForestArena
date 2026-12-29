"""Read-only menu pose checks. Pass an optional Android APK to verify the export."""
import hashlib
import json
import re
import sys
from pathlib import Path
from zipfile import ZipFile

from PIL import Image

here = Path(__file__).resolve().parent
root = here.parents[1]
records = json.loads((here / 'sources.json').read_text())
catalog_path = Path('forest_arena/data/resource_registry.json')
catalog = json.loads((root / catalog_path).read_text())
items = {item['id']: item for item in catalog['assets']}
assert {row['id'] for row in records} == {
    'fa.ui.character.' + cid + '.pose' for cid in ('ja-hyun', 'myo-ryung', 'yu-ran')
}

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def package_file(path):
    return 'assets/' + path.removeprefix('res://')

def remap(package, name):
    match = re.search(rb'^path="(res://[^"]+)"', package.read(name), re.M)
    assert match, name
    target = package_file(match[1].decode())
    assert package.getinfo(target).file_size > 0, target

for row in records:
    item = items[row['id']]
    path = root / row['source']
    assert digest(path) == row['sha256']
    assert digest(root / row['reference']) == row['reference_sha256']
    resource = (root / item['path'].removeprefix('res://')).read_text()
    assert 'path="res://' + row['source'] + '"' in resource
    assert 'region = Rect2(' + ', '.join(map(str, row['region'])) + ')' in resource
    x, y, w, h = row['region']
    assert [item['width'], item['height']] == [w, h]
    with Image.open(path) as image:
        assert image.mode == 'RGBA' and list(image.size) == row['dimensions']
        # Ignore the very faint transparent fringe in the generated PNG.
        box = image.getchannel('A').point(lambda a: 255 if a >= 10 else 0).getbbox()
        assert list(box) == row['alpha_bounds_at_10']
        left, top, right, bottom = box
        assert 0 <= x < left < right < x + w <= image.width
        assert 0 <= y < top < bottom < y + h <= image.height
        margin = (y + h - bottom) * 372 / h
        assert 5 < margin < 7, (row['id'], margin)
        print(row['id'], 'OK', round(margin, 2), 'px')
nabi = items['fa.ui.character.nabi.butterfly']
assert digest(root / nabi['path'].removeprefix('res://')) == '3b7f5e849c86602f4a746265c800e2746a25f75ea141c6e8ab4b610daa354eeb'
assert digest(here / 'preset-nabi.png') == digest(here.parent / 'roster-preset-art/preset-nabi.png')
print('Nabi asset and preset unchanged')
if len(sys.argv) > 1:
    with ZipFile(sys.argv[1]) as apk:
        assert json.loads(apk.read(package_file(str(catalog_path)))) == catalog
        for row in records:
            path = package_file(items[row['id']]['path'])
            if path not in apk.namelist():
                remap(apk, path + '.remap')
            remap(apk, package_file(row['source']) + '.import')
        remap(apk, package_file(nabi['path']) + '.import')
        assert not any('_workspace/' in n for n in apk.namelist())
        assert apk.testzip() is None
        print('APK registry, remaps, textures and archive OK')
