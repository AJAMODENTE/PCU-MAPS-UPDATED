import json

with open('android/app/src/main/assets/plans/campus_nav.json', 'r') as f:
    data = json.load(f)

for dest in data['destinations']:
    building = dest['building_id']
    id_ = dest['id']
    if building == 'newAcadBuilding':
        if id_.startswith('nab_nab_'):
            room = id_.split('_')[2]
            new_route = f'nab{room}.json'
        else:
            name = id_.replace('nab_', '').replace('_', ' ').title()
            has_digit = any(c.isdigit() for c in name)
            if not has_digit:
                name = name.lower()
            separator = ' ' if has_digit else '_'
            new_route = f'nab{separator}{name.replace(" ", separator)}.json'
        for step in dest['steps']:
            if step['route_file']:
                step['route_file'] = new_route
                break
    elif building == 'collegeBuilding':
        if id_.startswith('cb_cb_'):
            room = id_.split('_')[2]
            new_route = f'cb{room}.json'
        else:
            continue  # skip for now
        for step in dest['steps']:
            if step['route_file']:
                step['route_file'] = new_route
                break

with open('android/app/src/main/assets/plans/campus_nav.json', 'w') as f:
    json.dump(data, f, indent=4)