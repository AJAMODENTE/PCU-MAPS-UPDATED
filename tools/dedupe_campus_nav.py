import json
import os
import re
from typing import Dict, List, Set, Tuple


ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLANS_PATH = os.path.join(
    ROOT, "android", "app", "src", "main", "assets", "plans", "campus_nav.json"
)
ROUTES_DIR = os.path.join(
    ROOT, "android", "app", "src", "main", "assets", "routes"
)
BACKUP_PATH = PLANS_PATH + ".bak.dedupe"


def load_assets_routes() -> Set[str]:
    """Return set of route json filenames present under assets/routes."""
    if not os.path.isdir(ROUTES_DIR):
        return set()
    return {f for f in os.listdir(ROUTES_DIR) if f.lower().endswith(".json")}


def load_plan() -> Dict:
    with open(PLANS_PATH, "r", encoding="utf-8") as f:
        return json.load(f)


def save_plan(data: Dict):
    # Backup first
    if os.path.isfile(PLANS_PATH) and not os.path.isfile(BACKUP_PATH):
        with open(PLANS_PATH, "r", encoding="utf-8") as src, open(
            BACKUP_PATH, "w", encoding="utf-8"
        ) as dst:
            dst.write(src.read())
    with open(PLANS_PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)


FLOOR_QR_BY_BUILDING_PREFIX = {
    # building prefix -> function to map floor digit to scan_qr base
    # Known: NAB uses nab1_{floor}_floor_middle (underground, first, second...)
    "nab": lambda d: {
        0: "nab1_underground_floor_middle",
        1: "nab1_first_floor_middle",
        2: "nab1_second_floor_middle",
        3: "nab1_third_floor_middle",
        4: "nab1_fourth_floor_middle",
        5: "nab1_fifth_floor_middle",
        6: "nab1_sixth_floor_middle",
    },
    "cb": lambda d: {
        1: "cb1_first_floor_middle",
        2: "cb1_second_floor_middle",
        3: "cb1_third_floor_middle",
    },
    "shs": lambda d: {
        1: "shs1_first_floor_middle",
        2: "shs1_second_floor_middle",
        3: "shs1_third_floor_middle",
    },
    "jhs": lambda d: {
        1: "jhs1_first_floor_middle",
        2: "jhs1_second_floor_middle",
        3: "jhs1_third_floor_middle",
    },
    "elem": lambda d: {
        1: "elem1_first_floor_middle",
        2: "elem1_second_floor_middle",
    },
}


def infer_floor_from_filename(filename: str) -> Tuple[str, int]:
    """Infer building prefix and floor number from a route filename when possible.

    Returns (prefix, floor) where prefix is one of the keys in FLOOR_QR_BY_BUILDING_PREFIX
    if identifiable, otherwise ("", -1).
    """
    base = filename.lower()
    m = re.match(r"(nab|cb|shs|jhs|elem)[ _\-]?(\d{3})", base)
    if m:
        prefix = m.group(1)
        digits = m.group(2)
        floor = int(digits[0])
        return prefix, floor
    # also handle exact forms like nab508.json
    m2 = re.match(r"(nab|cb|shs|jhs|elem)(\d{3})", base)
    if m2:
        prefix = m2.group(1)
        floor = int(m2.group(2)[0])
        return prefix, floor
    return "", -1


def preferred_step_index_for_route(steps: List[Dict], route_file: str) -> int:
    """Find the index of the best step to keep for a given route_file.

    Preference: keep the step whose scan_qr matches the inferred floor for known buildings.
    Otherwise, keep the first occurrence.
    """
    prefix, floor = infer_floor_from_filename(route_file)
    if prefix and floor >= 0 and prefix in FLOOR_QR_BY_BUILDING_PREFIX:
        qr_map = FLOOR_QR_BY_BUILDING_PREFIX[prefix](floor)
        qr = qr_map.get(floor)
        if qr:
            for i, st in enumerate(steps):
                if (st.get("route_file") or "").strip() == route_file and st.get("scan_qr") == qr:
                    return i
    # fallback to first occurrence
    for i, st in enumerate(steps):
        if (st.get("route_file") or "").strip() == route_file:
            return i
    return -1


def dedupe_plan(plan: Dict, assets_routes: Set[str]) -> Tuple[Dict, Dict[str, int]]:
    """Return a new plan with duplicates pruned.

    Rules:
    - Define duplicate key by route_file (only for files present in assets_routes).
    - Keep only one destination overall per route_file; remaining destinations that only
      contributed duplicate route_files will be removed entirely.
    - Within a destination, if the same route_file appears on multiple steps, keep only one
      step (prefer correct floor when inferable).
    - Do NOT delete destinations that have no route_file at all (they might be informational),
      unless they are exact id duplicates seen already (rare; not expected here).
    """
    destinations = plan.get("destinations", [])

    # First pass: map route_file -> destination index we will keep
    keeper_for_route: Dict[str, int] = {}
    # Build new destinations list
    new_destinations: List[Dict] = []

    removed_dest_count = 0
    removed_step_count = 0

    for idx, dest in enumerate(destinations):
        steps = dest.get("steps", []) or []
        # Gather route files present in this destination
        route_files_here = [
            (st.get("route_file") or "").strip() for st in steps
            if (st.get("route_file") or "").strip()
        ]
        route_files_valid = [rf for rf in route_files_here if rf in assets_routes]

        # Resolve in-destination duplicate steps for valid route files
        if route_files_valid:
            seen_in_dest: Set[str] = set()
            keep_step_indexes: Set[int] = set()
            for rf in route_files_valid:
                if rf in seen_in_dest:
                    continue
                seen_in_dest.add(rf)
                keep_idx = preferred_step_index_for_route(steps, rf)
                if keep_idx >= 0:
                    keep_step_indexes.add(keep_idx)
            # Build filtered steps: keep all steps that are either non-route or among keep indexes;
            # drop route steps that are duplicates of a kept route_file.
            filtered_steps: List[Dict] = []
            kept_route_files: Set[str] = set()
            for i, st in enumerate(steps):
                rf = (st.get("route_file") or "").strip()
                if not rf:
                    filtered_steps.append(st)
                    continue
                if rf in assets_routes:
                    if i in keep_step_indexes and rf not in kept_route_files:
                        filtered_steps.append(st)
                        kept_route_files.add(rf)
                    else:
                        removed_step_count += 1
                        continue
                else:
                    # leave non-asset route_file steps untouched here; we won't use them for dedupe key
                    filtered_steps.append(st)
            dest["steps"] = filtered_steps

        # After internal step-dedupe, recompute valid route files
        steps = dest.get("steps", []) or []
        route_files_here = [
            (st.get("route_file") or "").strip() for st in steps
            if (st.get("route_file") or "").strip()
        ]
        route_files_valid = [rf for rf in route_files_here if rf in assets_routes]

        # If this destination has at least one valid route_file, decide if it's a duplicate across destinations
        if route_files_valid:
            # If any of its valid route_files is already claimed by another destination, then this dest
            # becomes a duplicate if it has no unique valid route_files.
            unique_valid = [rf for rf in route_files_valid if rf not in keeper_for_route]
            if unique_valid:
                # Claim all valid route_files here (so we don't keep other dests referencing same files)
                for rf in route_files_valid:
                    if rf not in keeper_for_route:
                        keeper_for_route[rf] = len(new_destinations)
                new_destinations.append(dest)
            else:
                # Entire destination contributes only duplicate route_files (already kept elsewhere) -> drop it
                removed_dest_count += 1
                continue
        else:
            # No valid route_file: keep as-is to be safe (could be informational destination)
            new_destinations.append(dest)

    new_plan = dict(plan)
    new_plan["destinations"] = new_destinations

    stats = {
        "removed_destinations": removed_dest_count,
        "removed_steps": removed_step_count,
        "kept_destinations": len(new_destinations),
        "unique_route_files_kept": len(keeper_for_route),
    }
    return new_plan, stats


def main():
    assets_routes = load_assets_routes()
    plan = load_plan()
    new_plan, stats = dedupe_plan(plan, assets_routes)
    save_plan(new_plan)
    print(
        f"Deduped campus_nav.json: removed_destinations={stats['removed_destinations']} "
        f"removed_steps={stats['removed_steps']} kept_destinations={stats['kept_destinations']} "
        f"unique_route_files_kept={stats['unique_route_files_kept']} assets_routes={len(assets_routes)}"
    )


if __name__ == "__main__":
    main()
