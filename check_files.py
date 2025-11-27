import os
import json

# Get all json files in assets
assets_dir = 'android/app/src/main/assets'
json_files = set()
for root, dirs, files in os.walk(assets_dir):
    for file in files:
        if file.endswith('.json'):
            json_files.add(file)

# Load campus_nav.json
with open('android/app/src/main/assets/plans/campus_nav.json', 'r') as f:
    data = json.load(f)

referenced = set()
for dest in data['destinations']:
    for step in dest['steps']:
        rf = step.get('route_file', '')
        if rf:
            referenced.add(rf)

missing_refs = referenced - json_files
extra_files = json_files - referenced

print("Referenced but not exist:", missing_refs)
print("Exist but not referenced:", extra_files)