#!/usr/bin/env python3
"""개발용 전투 실험장의 기술 조사표와 색인을 오프라인에서 대조한다."""

import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

# 공개 명단의 순서로, 각 캐릭터에게 실제로 있는 첫 칸과 마지막 칸.
SIZES = """
46 47 46 45 48 45 88 46 46 46
45 47 48 45 48 46 48 45 45 46
46 78 46 46 46 48 46 46 46 46
48 45 47 46 48 45 45 46 45 45
45 66 46 47 66 47 46 46 46 46
68 45 47 46 48 46
""".split()
SPLIT_FORMS = {
    5: ("4–6", "7–8"),
    31: ("4–7", "8"),
    34: ("4–5", "6"),
    35: ("4–6", "7–8"),
    55: ("4–6", "7–8"),
}
STYLES = (
    "근접 연타", "중량 강타", "공중 추격", "돌진", "거리 조절", "투사체",
    "광역", "설치", "독립 추적", "방어 반격", "회복 강화", "상태 제어",
)
HITS = r"(?:최대 )?\d+(?:[–+×]\d+)?"
NORMAL = re.compile(rf"(?:\?|가변|1\+n|{HITS}(?:\({HITS}\))?(?:\[\d+\])?)(?: .+)?")
SUPER = re.compile(rf".+ · ({HITS}|\?) 〔(\d\d)〕")
SOURCE = re.compile(r"\[입력·형태별 근거\]\((https://wikiwiki.jp/jus/バトル/[^/\s)]+)\) · \*\*(\d\d) ([^*]+)\*\*")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def parse_table(block, title):
    lines = block.splitlines()
    require(len(lines) >= 3, f"{title} 표 내용 누락")
    rows = []
    for line in lines:
        cells = [cell.strip() for cell in line.split("|")]
        require(len(cells) == 5 and not cells[0] and not cells[-1] and all(cells[1:4]),
                f"{title} 표에 빈 셀이나 열 오류가 있음 — {line}")
        rows.append(cells[1:4])
    require(rows[1] == ["---"] * 3, f"{title} 표 구분선 오류")
    return [rows[0], *rows[2:]]


def check_forms(title, tables, forms, action):
    require(len(tables) == 2 * len(forms), f"{title} 형태별 입력표 누락")
    cells = []
    for i, form in enumerate(forms):
        base, extra = tables[2 * i:2 * i + 2]
        label = base[0][0]
        if form:
            require(label.startswith("입력 · ") and label.endswith(" " + form) and form + "칸" in action,
                    f"{title} {form}칸 기본기 또는 특수행동 누락")
        else:
            require(label == "입력", f"{title} 입력표 제목 오류")
        require(base[0][1:] == ["약", "강"] and [row[0] for row in base[1:]] == ["중립", "옆", "위", "공중"],
                f"{title} 지상기 또는 공중기 누락")
        require(extra[0] == ["교체 공격", "가드 붕괴", "터치"] and len(extra) == 2,
                f"{title} 교체·가드 붕괴·터치 입력 누락")
        cells.extend(cell for row in base[1:] for cell in row[1:])
        cells.extend(extra[1])
    for cell in cells:
        require(NORMAL.fullmatch(cell), f"{title} 기본기 타수 오류 — {cell}")
    return cells


def check_film(row, title, tables, forms, action):
    """Compare the runtime catalogue with the survey, independently of the film exporter."""
    require(row["id"] + " " + row["name"] == title, f"{title} 실험장 인물 불일치")
    expected = []
    for i, _ in enumerate(forms):
        base, extra = tables[2*i:2*i+2]
        form = "공통" if len(forms) == 1 else base[0][0].split(" · ")[1] + "칸"
        for direction, weak, strong in base[1:]:
            expected.extend([(direction + " 약", form, weak), (direction + " 강", form, strong)])
        expected.extend((name, form, cell) for name, cell in zip(("교체 공격", "가드 붕괴", "터치 공격"), extra[1]))
        desc = action.split("**")[-1].strip()
        if len(forms) > 1:
            desc = re.sub(r"^\d+(?:–\d+)?칸 ", "", desc.split(", ")[i])
        expected.append(("특수행동", form, desc))
    for size, a, b in tables[-1][1:]:
        for suffix, cell in zip("AB", (a, b)):
            expected.append((f"{size}칸 필살기 {suffix}", size+"칸", cell))
    require(len(row["moves"]) == len(expected), f"{title} 실험장 입력 개수 불일치")
    for n, ((label, form, text), m) in enumerate(zip(expected, row["moves"]), 1):
        tag = f"{title} {n}번 {label}"
        require((m["no"],m["label"],m["form"]) == (n,label,form), tag+" 형태와 입력 불일치")
        require(1 <= m["set"] <= 12 and m["count"] >= 0 and m["gap"] > 0 and m["impact"] > 0, tag+" 동작 오류")
        if "필살기" in label:
            require(text == f"{m['hint']} · {m['hits']} 〔{m['set']:02}〕", tag+" 필살기 불일치")
        elif label == "특수행동":
            require(m["hint"] == text, tag+" 특수행동 불일치")
        else:
            require(text in [m["hits"], m["hits"]+" "+m["hint"]], tag+" 기술 특징 불일치")
        if m["hits"].isdecimal():
            require(int(m["hits"]) == m["count"], tag+" 고정 타수 불일치")


def verify(root):
    roster = json.loads((root/"scripts/combat_lab/lab_roster.json").read_text(encoding="utf-8"))
    require(len(roster) == 56, "실험장 캐릭터 수 불일치")
    directory = root / "docs/gameplay/combat-lab-survey"
    index = (directory / "README.md").read_text(encoding="utf-8")
    names, sources = set(), set()
    links, counts, sizes = defaultdict(list), Counter(), Counter()
    normal, supers = [], []
    for start in range(1, 57, 10):
        end = min(start + 9, 56)
        page = directory / f"{start:02}-{end:02}.md"
        sections = re.split(r"^## ", page.read_text(encoding="utf-8"), flags=re.MULTILINE)[1:]
        require(len(sections) == end - start + 1, f"{page.name} 인원 수 오류")
        for number, section in enumerate(sections, start):
            blocks = section.strip().split("\n\n")
            title = blocks[0]
            name = title[3:].strip()
            require(title.startswith(f"{number:02} ") and name and name not in names, f"{title} 번호 또는 이름 중복")
            names.add(name)
            source = SOURCE.fullmatch(blocks[1]) if len(blocks) > 1 else None
            require(source and source[1] not in sources, f"{title} 근거 링크 누락 또는 중복")
            sources.add(source[1])
            code = int(source[2])
            require(1 <= code <= 12 and STYLES[code - 1] == source[3], f"{title} 세트 번호와 이름 불일치")
            slug = title.lower().replace(".", "").replace(" ", "-")
            links[code].append(f"[{title}]({page.name}#{slug})")
            action = [b for b in blocks if re.fullmatch(r"\*\*특수행동\*\* +\S.*", b)]
            require(len(action) == 1 and len(blocks) > 3 and not blocks[2].startswith(("*", "|")),
                    f"{title} 특수행동 또는 실험 제안 누락")
            tables = [parse_table(b, title) for b in blocks if b.startswith("|")]
            forms = SPLIT_FORMS.get(number, ("",))
            normal.extend(check_forms(title, tables[:-1], forms, action[0]))
            special = tables[-1]
            first, last = map(int, SIZES[number - 1])
            expected = [str(n) for n in range(first, last + 1)]
            require(special[0] == ["칸", "필살기 A", "필살기 B"] and [r[0] for r in special[1:]] == expected,
                    f"{title} 칸별 필살기 A·B 누락 — {expected}")
            require(roster[number-1]["kit"] == code, title+" 대표 세트 불일치")
            check_film(roster[number-1], title, tables, forms, action[0])
            sizes.update(expected)
            for size, a, b in special[1:]:
                for cell in (a, b):
                    move = SUPER.fullmatch(cell)
                    require(move and 1 <= int(move[2]) <= 12, f"{title} {size}칸 타수 또는 세트 오류 — {cell}")
                    counts[int(move[2])] += 1
                    supers.append(move[1])

    require(len(normal) == 61 * 11 and len(supers) == 340, "기본기 또는 필살기 집계 오류")
    for code, label in enumerate(STYLES, 1):
        style = f"{code:02} {label}"
        expected = f"- **{style}** " + " · ".join(links[code])
        require(links[code] and expected in index.splitlines(), f"색인 링크 불일치 — {style}")
        require(counts[code] and f"| {style} | {counts[code]} |" in index, f"필살기 집계 불일치 — {style}")
    for size, count in sizes.items():
        require(f"{size}칸 {count}개" in index, f"{size}칸 집계 불일치")
    unknown = sum(c.startswith("?") for c in normal + supers)
    variable = sum(c.startswith(("가변", "1+n")) for c in normal)
    require(f"타수 미확인 {unknown}건" in index and f"타수 상한 미정 {variable}건" in index, "타수 미확인 집계 불일치")
    print(f"OK 전투 {len(names)}명 · 기본기 표 {len(normal) // 11}개 · 칸 {sum(sizes.values())}개 · "
          f"필살기 {len(supers)}개 · 세트 {len(counts)}개 · 타수 미확인 {unknown}건 · 상한 미정 {variable}건")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", type=Path, default=Path(__file__).resolve().parents[2])
    try:
        verify(parser.parse_args().project_root)
    except (OSError, ValueError) as exc:
        raise SystemExit(f"기술 조사표 검사 실패 — {exc}") from exc
