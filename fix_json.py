import json

# Load the JSON file
with open('android/app/src/main/assets/plans/campus_nav.json', 'r') as f:
    data = json.load(f)

# Define the QR to floor mapping
qr_floors = {
    "nab1_underground_floor_middle": "underground",
    "nab1_first_floor_middle": "1st",
    "nab1_second_floor_middle": "2nd",
    "nab1_third_floor_middle": "3rd",
    "nab1_fourth_floor_middle": "4th",
    "nab1_fifth_floor_middle": "5th",
    "nab1_sixth_floor_middle": "6th",
    "qr_jhs_1": "1st",
    "qr_jhs_2": "2nd",  # Assuming
    "qr_jhs_second_floor": "2nd",
    "qr_jhs_third_floor": "3rd",
    "qr_elementary_first_floor": "1st",
    "qr_elem_first_floor_2": "1st",
    "qr_elem_second_floor": "2nd",
    "qr_elem_second_floor_2": "2nd",
    "qr_college_building_first_floor": "1st",
    "qr_college_building_second_floor": "2nd",
    "qr_college_building_third_floor": "3rd",
    "qr_shs_indoor_2": "1st",  # Single floor
    "qr_shs_indoor_3": "1st",
    "qr_shs_indoor_4": "1st",
    "qr_shs_indoor_5": "1st",
    "qr_college_building": "1st",  # Assuming
}

# Function to get ordinal
def get_ordinal(floor):
    if floor == "underground":
        return "underground"
    else:
        return floor

# For each destination
for dest in data['destinations']:
    display_name = dest['display_name']
    steps = dest['steps']
    
    # Find the destination_floor: the floor of the QR with route_file set
    dest_floor = None
    for step in steps:
        if step['route_file']:
            qr = step['scan_qr']
            if qr in qr_floors:
                dest_floor = qr_floors[qr]
                break
    
    if dest_floor is None:
        # If no route_file set, perhaps it's the first QR's floor
        if steps:
            qr = steps[0]['scan_qr']
            if qr in qr_floors:
                dest_floor = qr_floors[qr]
    
    if dest_floor is None:
        continue  # Skip if can't determine
    
    dest_ordinal = get_ordinal(dest_floor)
    
    # Now fix each step
    for step in steps:
        qr = step['scan_qr']
        qr_floor = qr_floors.get(qr, dest_floor)  # If not in map, assume same as dest
        
        if qr_floor == dest_floor:
            # Keep route_file, set arrival_message
            step['arrival_message'] = f"Follow the arrows to {display_name}."
        else:
            # Set route_file to "", set arrival_message
            step['route_file'] = ""
            step['arrival_message'] = f"Go to the {dest_ordinal} floor and scan the {dest_ordinal}-floor QR to start navigation."
    
    # Ensure final_arrival_message
    dest['final_arrival_message'] = f"You have arrived at {display_name}."

# Save the JSON file
with open('android/app/src/main/assets/plans/campus_nav.json', 'w') as f:
    json.dump(data, f, indent=4)
