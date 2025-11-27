"""Condense the verbose campus_nav.json into a minimal schema.

Original (repetitive) entries shape:
[
  {"scan_qr": "nab1_first_floor_middle", "route_file": "auditor.json", "arrival_message": "Follow..."},
  {"scan_qr": "nab1_second_floor_middle", "route_file": "", "arrival_message": "Go to the 1st floor..."},
  ...
]

Target minimal schema per destination:
[
  {
    "destination": "Auditor And Quality Assurance Office",
    "correct_qr": "nab1_first_floor_middle",
    "route_file": "auditor.json"
  },
  ...
]

Strategy:
- Group records by resolved destination / route_file (prefer using route_file to infer name).
- Keep only the entry whose route_file is non-empty (the correct floor QR).
- Derive a destination name from route_file (strip .json, replace underscores with spaces) unless a name field exists.
- Output condensed list to campus_nav_min.json next to original.

Run:
  python tools/condense_campus_nav.py

This script is idempotent and will not overwrite existing minimal file unless forced with --overwrite.
"""
from __future__ import annotations
import json, argparse, re, sys, pathlib

SRC = pathlib.Path('android/app/src/main/assets/plans/campus_nav.json')
DEST = pathlib.Path('android/app/src/main/assets/plans/campus_nav_min.json')

def infer_destination(route_file: str) -> str:
    name = route_file.rsplit('/', 1)[-1].removesuffix('.json')
    # Normalize underscores / stray tokens
    name = re.sub(r'[_\-]+', ' ', name).strip()
    # Title case but keep common ALL CAPS abbreviations
    return ' '.join(w if w.isupper() else w.capitalize() for w in name.split())

def load_verbose(path: pathlib.Path):
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
        # Support two shapes:
        # 1) Flat list of records
        # 2) { "destinations": [ { id, display_name, steps: [ {scan_qr, route_file, ...}, ... ] }, ... ] }
        if isinstance(data, list):
            return data
        if isinstance(data, dict) and isinstance(data.get('destinations'), list):
            # Normalize to flat list of {destination, correct_qr, route_file} candidates
            flat = []
            for dest in data['destinations']:
                display = (dest.get('display_name') or dest.get('id') or '').strip()
                steps = dest.get('steps') or []
                for st in steps:
                    flat.append({
                        'destination': display,
                        'scan_qr': st.get('scan_qr') or '',
                        'route_file': (st.get('route_file') or '').strip(),
                    })
            return flat
        print(f'ERROR: Unexpected JSON structure in {path}: {type(data)}', file=sys.stderr)
        return []
    except FileNotFoundError:
        print(f'WARNING: {path} not found; nothing to condense.')
        return []
    except Exception as e:
        print(f'ERROR: Failed reading {path}: {e}', file=sys.stderr)
        return []

def condense(records: list[dict]) -> list[dict]:
    groups: dict[str, list[dict]] = {}
    for r in records:
        route_file = (r.get('route_file') or '').strip()
        if not route_file:
            # Still group by a synthetic key so we can later pick a representative if needed
            route_file = f'_empty_{r.get("scan_qr", "")}'
        groups.setdefault(route_file, []).append(r)

    condensed = []
    for route_file, rows in groups.items():
        if route_file.startswith('_empty_'):
            # Skip groups that never had a valid route file
            continue
        # Pick the first row that references this route file (correct floor)
        correct_row = next((r for r in rows if (r.get('route_file') or '').strip()), rows[0])
        qr = correct_row.get('scan_qr') or ''
        destination = (correct_row.get('destination') or '').strip() or infer_destination(route_file)
        condensed.append({
            'destination': destination,
            'correct_qr': qr,
            'route_file': route_file,
        })
    # Stable sort for Git diffs
    condensed.sort(key=lambda d: (d['destination'].lower(), d['route_file'].lower()))
    return condensed

def main(argv: list[str]):
    ap = argparse.ArgumentParser(description='Condense campus_nav.json to minimal schema.')
    ap.add_argument('--overwrite', action='store_true', help='Overwrite existing minimal file if it already exists.')
    args = ap.parse_args(argv)

    verbose = load_verbose(SRC)
    if not verbose:
        print('No data to condense.')
        return 0

    result = condense(verbose)
    if DEST.exists() and not args.overwrite:
        print(f'{DEST} already exists. Use --overwrite to regenerate.')
        return 0

    DEST.write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(f'Wrote {len(result)} condensed destinations to {DEST}')
    return 0

if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))
