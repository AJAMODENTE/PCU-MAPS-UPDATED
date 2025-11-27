import json
import os
import re
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(__file__))
PLANS = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'assets', 'plans', 'campus_nav.json')
ROUTES_DIR = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'assets', 'routes')

QR_CB = {
    1: 'qr_college_building_first_floor',
    2: 'qr_college_building_second_floor',
    3: 'qr_college_building_third_floor',
}

QR_NAB = {
    'UG': 'nab1_underground_floor_middle',
    1: 'nab1_first_floor_middle',
    2: 'nab1_second_floor_middle',
    3: 'nab1_third_floor_middle',
    4: 'nab1_fourth_floor_middle',
    5: 'nab1_fifth_floor_middle',
    6: 'nab1_sixth_floor_middle',
}

ORD = {1:'1st',2:'2nd',3:'3rd',4:'4th',5:'5th',6:'6th'}

# Load current plan
with open(PLANS, 'r', encoding='utf-8') as f:
    plan = json.load(f)

# Collect route filenames
route_files = set(os.listdir(ROUTES_DIR))

# Helper: clean weird bullet character
# Replace common mojibake sequences for the bullet '•'. We just search raw substrings.
defect_sequences = ["â€¢", "Ã¢â‚¬Â¢"]  # include observed variants; extend as needed

def fix_bullets(s: str) -> str:
    if not isinstance(s, str):
        return s
    out = s
    for seq in defect_sequences:
        if seq in out:
            out = out.replace(seq, '•')
    return out

# Extract primary number from cbXXX.json, nabXXX*, or names like 'nab 307 computer laboratory 11.json'
_num_re = re.compile(r"(\d{3})")

def parse_room_number_from_filename(name: str):
    m = _num_re.search(name)
    if not m:
        return None
    try:
        return int(m.group(1))
    except Exception:
        return None


def build_cb_steps(room_num: int, route_file: str, follow_msg: str):
    floor = room_num // 100
    steps = []
    # Build 1..3 floors
    for fl in (1,2,3):
        qr = QR_CB[fl]
        if fl == floor:
            steps.append({
                'scan_qr': qr,
                'route_file': route_file,
                'arrival_message': follow_msg,
            })
        else:
            # prompt to go to correct floor
            steps.append({
                'scan_qr': qr,
                'route_file': '',
                'arrival_message': f"Go to the {ORD[floor]} floor and scan the {ORD[floor]}-floor QR to start navigation.",
            })
    return steps


def build_nab_steps(level_key, route_file: str, follow_msg: str):
    # level_key can be 'UG' or 1..6
    steps = []
    for k in ('UG',1,2,3,4,5,6):
        qr = QR_NAB[k]
        if k == level_key:
            steps.append({
                'scan_qr': qr,
                'route_file': route_file,
                'arrival_message': follow_msg,
            })
        else:
            # prompt to go to correct floor/underground
            if level_key == 'UG':
                msg = 'Go to the Underground floor and scan the Underground QR to start navigation.'
            else:
                msg = f"Go to the {ORD[level_key]} floor and scan the {ORD[level_key]}-floor QR to start navigation."
            steps.append({
                'scan_qr': qr,
                'route_file': '',
                'arrival_message': msg,
            })
    return steps


def first_non_empty_route_step(steps):
    for s in steps or []:
        rf = s.get('route_file')
        if isinstance(rf, str) and rf.strip():
            return s
    return None


new_dests = []
for d in plan.get('destinations', []):
    d = dict(d)  # shallow copy
    d['display_name'] = fix_bullets(d.get('display_name'))
    d['final_arrival_message'] = fix_bullets(d.get('final_arrival_message'))

    rf = d.get('steps')
    keep_follow_msg = None
    if rf:
        s = first_non_empty_route_step(rf)
        if s:
            keep_follow_msg = fix_bullets(s.get('arrival_message'))
    if not keep_follow_msg:
        # Default generic
        keep_follow_msg = f"Follow the arrows to {d.get('display_name','this destination')}."

    # Determine route file, if present and valid
    current_route = None
    for s in (d.get('steps') or []):
        name = s.get('route_file') or ''
        base = os.path.basename(name)
        if base in route_files:
            current_route = base
            break
    if not current_route:
        # No known route file present; keep the destination unchanged except bullet fixes
        new_dests.append(d)
        continue

    base = current_route.lower()

    # College Building branch
    if base.startswith('cb'):
        num = parse_room_number_from_filename(base)
        if not num:
            new_dests.append(d)  # don't guess non-numeric CB
            continue
        d['building_id'] = 'collegeBuilding'
        d['steps'] = build_cb_steps(num, current_route, keep_follow_msg)
        new_dests.append(d)
        continue

    # NAB branch
    if base.startswith('nab'):
        # Try to extract number if any
        num = parse_room_number_from_filename(base)
        if num is None:
            # For descriptive files, attempt to infer from old steps scan_qr
            level_key = None
            for s in (d.get('steps') or []):
                qr = s.get('scan_qr') or ''
                if qr == 'nab1_underground_floor_middle':
                    level_key = 'UG' if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_first_floor_middle':
                    level_key = 1 if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_second_floor_middle':
                    level_key = 2 if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_third_floor_middle':
                    level_key = 3 if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_fourth_floor_middle':
                    level_key = 4 if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_fifth_floor_middle':
                    level_key = 5 if (s.get('route_file') or '') else level_key
                elif qr == 'nab1_sixth_floor_middle':
                    level_key = 6 if (s.get('route_file') or '') else level_key
            if level_key is None:
                # fallback: assume first floor
                level_key = 1
        else:
            # Map 0xx to UG, others by hundreds digit
            hundreds = num // 100
            level_key = 'UG' if hundreds == 0 else hundreds
            # bound 1..6
            if level_key != 'UG':
                level_key = max(1, min(6, level_key))
        d['building_id'] = 'newAcadBuilding'
        d['steps'] = build_nab_steps(level_key, current_route, keep_follow_msg)
        new_dests.append(d)
        continue

    # Not CB or NAB: leave unchanged beyond bullet fixes
    new_dests.append(d)

# Reorder: NAB block, then College block, then others
nab_block = [d for d in new_dests if d.get('building_id') == 'newAcadBuilding']
cb_block = [d for d in new_dests if d.get('building_id') == 'collegeBuilding']
other_block = [d for d in new_dests if d.get('building_id') not in ('newAcadBuilding','collegeBuilding')]

fixed = {'destinations': nab_block + cb_block + other_block}

# Write back (backup original)
bak_path = PLANS + '.bak.repair'
if not os.path.exists(bak_path):
    try:
        with open(bak_path, 'w', encoding='utf-8') as f:
            json.dump(plan, f, ensure_ascii=False, indent=2)
    except Exception:
        pass

with open(PLANS, 'w', encoding='utf-8') as f:
    json.dump(fixed, f, ensure_ascii=False, indent=2)

print(f"Rewrote campus_nav.json: NAB={len(nab_block)} CB={len(cb_block)} OTHER={len(other_block)} total={len(new_dests)}")
