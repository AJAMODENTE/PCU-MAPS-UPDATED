"""Sort campus_nav.json entries for readability.

Rules:
- Keep data identical; only reorder the list.
- Building blocks order: College Building (CB), NAB, Elem, JHS, SHS.
- Within each building block, sort by floor (basement/underground first for NAB; otherwise ascending floors).
- Within the same floor, sort by room number if present (numerically), then by destination name.
- For entries without a room number, place them last within that building's block.

Input/Output: android/app/src/main/assets/plans/campus_nav.json (in-place).

Run:
  python tools/sort_campus_nav.py
"""
from __future__ import annotations
import json, re, pathlib, sys

PATH = pathlib.Path('android/app/src/main/assets/plans/campus_nav.json')

BUILDING_ORDER = ['CB', 'NAB', 'ELEM', 'JHS', 'SHS']

ORDINALS = {
    'underground': 0,
    'basement': 0,
    'ground': 1,
    'first': 1, '1st': 1,
    'second': 2, '2nd': 2,
    'third': 3, '3rd': 3,
    'fourth': 4, '4th': 4,
    'fifth': 5, '5th': 5,
    'sixth': 6, '6th': 6,
    'seventh': 7, '7th': 7,
    'eighth': 8, '8th': 8,
    'ninth': 9, '9th': 9,
    'tenth': 10, '10th': 10,
}

# Identify building from route_file or correct_qr heuristics
def infer_building(entry: dict) -> str:
    rf = (entry.get('route_file') or '').lower()
    qr = (entry.get('correct_qr') or '').lower()
    dest = (entry.get('destination') or '').lower()
    if rf.startswith('cb') or 'qr_college_building' in qr:
        return 'CB'
    if rf.startswith('nab') or qr.startswith('nab') or 'new academic building' in dest or 'nab ' in rf:
        return 'NAB'
    if rf.startswith('elem') or 'elementary' in qr or 'elementary' in dest or 'elem' in rf:
        return 'ELEM'
    if rf.startswith('jhs') or 'jhs' in qr or 'junior' in dest:
        return 'JHS'
    if rf.startswith('shs') or 'shs' in qr or 'senior' in dest:
        return 'SHS'
    # Fallback by filename prefix
    if rf:
        head = rf.split()[0].split('_')[0]
        if head in {'cb','nab','elem','jhs','shs'}:
            return head.upper()
    return 'ZZ'  # unknown goes last overall

_floor_token_re = re.compile(r'(underground|basement|ground|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|[0-9]+(?:st|nd|rd|th)?)?_?floor')
_num_re = re.compile(r'(\d{2,3})')

# Extract a floor rank from QR id
def infer_floor_rank(entry: dict) -> float:
    qr = (entry.get('correct_qr') or '').lower()
    m = _floor_token_re.search(qr)
    if not m:
        # Some QRs like 'qr_college_building' have no explicit floor; treat as very high rank (last)
        return 10_000.0
    token = (m.group(1) or '').lower()
    if token in ORDINALS:
        return float(ORDINALS[token])
    # numeric like '3rd' or just '3'
    num = re.sub(r'[^0-9]', '', token)
    if num.isdigit():
        return float(int(num))
    return 10_000.0

# Extract room number from route_file or destination
# Prefer 3-digit, else 2-digit; returns (has_room, room_num)
def infer_room(entry: dict) -> tuple[int, int]:
    rf = (entry.get('route_file') or '')
    dest = (entry.get('destination') or '')
    # Prioritize numbers that look like room numbers in filename
    candidates = _num_re.findall(rf) or _num_re.findall(dest)
    if not candidates:
        return (0, 9999)
    # Choose the most plausible numeric token: prefer 3-digit; else smallest 2+ digit
    best = None
    for c in candidates:
        if len(c) == 3:
            best = c
            break
        if best is None:
            best = c
    try:
        return (1, int(best))
    except Exception:
        return (0, 9999)

# Building-specific adjustments: For NAB, ensure basement first (rank 0)
# Our ORDINALS already map 'underground'/'basement' to 0, so nothing special required


def building_key(b: str) -> int:
    try:
        return BUILDING_ORDER.index(b)
    except ValueError:
        return 999


def sort_entries(entries: list[dict]) -> list[dict]:
    decorated = []
    for e in entries:
        b = infer_building(e)
        floor = infer_floor_rank(e)
        has_room, room = infer_room(e)
        # Entries without room go last within building: use (1 - has_room) inverse in key at the end
        decorated.append((
            building_key(b),
            b,
            floor,
            0 if has_room else 1,  # 0: has room (comes first), 1: no room (later)
            room,
            (e.get('destination') or '').lower(),
            e,
        ))
    decorated.sort(key=lambda t: (t[0], t[2], t[3], t[4], t[5]))
    return [t[-1] for t in decorated]


def main(argv: list[str]) -> int:
    try:
        data = json.loads(PATH.read_text(encoding='utf-8'))
        if not isinstance(data, list):
            print('Expected a JSON array at top-level; aborting.', file=sys.stderr)
            return 2
    except FileNotFoundError:
        print(f'{PATH} not found', file=sys.stderr)
        return 1
    except Exception as e:
        print(f'Failed to read {PATH}: {e}', file=sys.stderr)
        return 1

    sorted_list = sort_entries(data)
    PATH.write_text(json.dumps(sorted_list, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    print(f'Sorted {len(sorted_list)} entries in-place at {PATH}')
    return 0

if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
