#!/usr/bin/env python3
"""실험장 영상 제작용 reels.json에서 실행에 필요한 입력만 내보낸다."""
import argparse
import json
from pathlib import Path

DEST = Path(__file__).resolve().parents[2] / 'scripts/combat_lab/lab_roster.json'
MOVE_KEYS = ('no', 'label', 'form', 'hint', 'hits', 'set', 'kind', 'count', 'impact',
             'gap', 'heavy', 'air', 'up', 'down', 'lift', 'kick', 'guard')


def convert(episodes):
    lines = ['[']
    for person in episodes:
        meta = {k: person[k] for k in ('id', 'name', 'kit', 'shared')}
        lines.append('  ' + json.dumps(meta, ensure_ascii=False)[:-1] + ', "moves": [')
        for move in person['moves']:
            info = {k: move[k] for k in MOVE_KEYS}
            lines.append('    ' + json.dumps(info, ensure_ascii=False) + ',')
        lines[-1] = lines[-1][:-1]
        lines.append('  ]},')
    lines[-1] = lines[-1][:-1]
    return '\n'.join(lines + [']', ''])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('reels', type=Path)
    args = parser.parse_args()
    rendered = convert(json.loads(args.reels.read_text(encoding='utf-8')))
    if len(json.loads(rendered)) != 56:
        parser.error('56명 영상 구성표가 필요합니다.')
    DEST.write_text(rendered, encoding='utf-8')
