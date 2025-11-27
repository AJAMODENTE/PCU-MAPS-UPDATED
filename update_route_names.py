import os
import json

assets_dir = 'android/app/src/main/assets'

for root, dirs, files in os.walk(assets_dir):
    for file in files:
        if file.endswith('.json') and file not in ['campus_nav.json', 'buildings_qr.json', 'outdoor_nav.json']:
            filepath = os.path.join(root, file)
            with open(filepath, 'r') as f:
                data = json.load(f)
            route_name = file.replace('.json', '')
            data['route_name'] = route_name
            with open(filepath, 'w') as f:
                json.dump(data, f, indent=4)
            print(f"Updated {file} to route_name: {route_name}")