import json, os, re
from math import inf

CAMPUS_NAV = 'android/app/src/main/assets/plans/campus_nav.json'
ASSETS_DIR = 'android/app/src/main/assets'

# Simple Levenshtein implementation
def lev(a,b):
    if a==b: return 0
    if not a: return len(b)
    if not b: return len(a)
    dp = list(range(len(b)+1))
    for i,ca in enumerate(a,1):
        prev = dp[0]
        dp[0]=i
        for j,cb in enumerate(b,1):
            cur = dp[j]
            if ca==cb:
                dp[j]=prev
            else:
                dp[j]=min(prev+1, dp[j]+1, dp[j-1]+1)
            prev=cur
    return dp[-1]

# Normalize (lowercase, remove spaces/underscores)
norm = lambda s: re.sub(r'[ _]', '', s.lower())

with open(CAMPUS_NAV,'r',encoding='utf-8') as f:
    data = json.load(f)

asset_jsons = [f for f in os.listdir(ASSETS_DIR) if f.lower().endswith('.json')]
asset_norm_map = {norm(f): f for f in asset_jsons}

missing_pairs = []
for dest in data.get('destinations',[]):
    for step in dest.get('steps',[]):
        rf = step.get('route_file','')
        if not rf: continue
        if rf in asset_jsons: continue
        nrf = norm(rf)
        if nrf in asset_norm_map: # normalization match already handled by sync script
            continue
        missing_pairs.append((dest.get('id'), rf))

suggestions = []
for dest_id, rf in missing_pairs:
    nrf = norm(rf)
    # rank by distance + length difference penalty
    scored = []
    for asset in asset_jsons:
        na = norm(asset)
        d = lev(nrf, na)
        # small bonus if first token matches
        tokens_r = rf.lower().replace('_',' ').split()
        tokens_a = asset.lower().replace('_',' ').split()
        if tokens_r and tokens_a and tokens_r[0]==tokens_a[0]:
            d -= 0.5
        scored.append((d, asset))
    scored.sort(key=lambda x: x[0])
    top = [s for s in scored[:5]]
    suggestions.append({
        'destination_id': dest_id,
        'route_file_in_campus_nav': rf,
        'suggested_assets': top
    })

print(json.dumps({'missing': len(missing_pairs), 'suggestions': suggestions}, indent=2))
