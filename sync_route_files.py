import json, os, re, shutil

CAMPUS_NAV_PATH = os.path.join('android','app','src','main','assets','plans','campus_nav.json')
ASSETS_DIR = os.path.join('android','app','src','main','assets')
BACKUP_PATH = CAMPUS_NAV_PATH + '.bak.routesync'

# Normalization: lowercase, remove spaces + underscores
def norm(s: str) -> str:
    return re.sub(r'[ _]', '', s.lower())

# Discover all route json asset files (exclude plans folder contents)
asset_routes = {}
for root, _, files in os.walk(ASSETS_DIR):
    # Skip the plans directory that contains campus_nav.json etc.
    if os.path.relpath(root, ASSETS_DIR).startswith('plans'):
        continue
    for f in files:
        if f.lower().endswith('.json'):
            path = os.path.relpath(os.path.join(root,f), ASSETS_DIR)
            base = f
            asset_routes[base] = path

# Build normalized lookup (first-win kept shortest path)
normalized_lookup = {}
for base, rel in asset_routes.items():
    key = norm(base)
    if key not in normalized_lookup or len(rel) < len(normalized_lookup[key]):
        normalized_lookup[key] = rel

with open(CAMPUS_NAV_PATH,'r',encoding='utf-8') as f:
    data = json.load(f)

changes = []
missing = []
for dest in data.get('destinations',[]):
    for step in dest.get('steps',[]):
        rf = step.get('route_file','')
        if not rf:
            continue
        # Already exact match?
        if rf in asset_routes:
            continue
        # Try normalized match against base names
        nrf = norm(rf)
        match_path = normalized_lookup.get(nrf)
        if match_path:
            # Use actual base filename from match_path
            actual_base = os.path.basename(match_path)
            if actual_base != rf:
                changes.append((dest.get('id'), rf, actual_base))
                step['route_file'] = actual_base
        else:
            missing.append((dest.get('id'), rf))

if changes or missing:
    # Backup original if not yet
    if not os.path.exists(BACKUP_PATH):
        shutil.copyfile(CAMPUS_NAV_PATH, BACKUP_PATH)

    with open(CAMPUS_NAV_PATH,'w',encoding='utf-8') as f:
        json.dump(data, f, indent=4, ensure_ascii=False)

report = {
    'total_asset_routes': len(asset_routes),
    'updated_route_files': len(changes),
    'missing_route_files': len(missing),
    'changes': changes,
    'missing': missing
}
print(json.dumps(report, indent=2, ensure_ascii=False))

print('\nDone. If missing_route_files > 0 you can:')
print(' 1) Rename the asset JSON to match campus_nav route_file value, OR')
print(' 2) Manually set campus_nav step route_file to an existing asset file, OR')
print(' 3) Add an alias asset file (copy & rename) to preserve both names while transitioning.')
