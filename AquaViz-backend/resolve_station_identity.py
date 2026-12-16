
import json
import re
import hashlib
from pathlib import Path
from collections import Counter
from math import radians, sin, cos, sqrt, atan2


# ============================================================
# CONFIGURATION
# ============================================================

BASE_DIR = Path(__file__).resolve().parent

INPUT_DIR = BASE_DIR / "nwdp_station_metadata"
CLASSIFICATION_FILE = BASE_DIR / "metadata_classification_report.json"
OUTPUT_DIR = BASE_DIR / "resolved_nwdp_station_metadata"

# Final grouping threshold
DISTANCE_GROUP_METRES = 1000

EARTH_RADIUS_METRES = 6371000


# ============================================================
# HELPER FUNCTIONS
# ============================================================

def normalize_text(value):
    if value is None:
        return ""

    return re.sub(r"\s+", " ", str(value).strip()).casefold()


def parse_coordinate(value, is_latitude=True):
    try:
        number = float(value)

        if is_latitude and not -90 <= number <= 90:
            return None

        if not is_latitude and not -180 <= number <= 180:
            return None

        return number

    except (TypeError, ValueError):
        return None


def get_coordinates(metadata):
    latitude = parse_coordinate(
        metadata.get("latitude"), is_latitude=True
    )
    longitude = parse_coordinate(
        metadata.get("longitude"), is_latitude=False
    )

    if latitude is None or longitude is None:
        return None

    return latitude, longitude


def calculate_distance(coord1, coord2):
    lat1, lon1 = coord1
    lat2, lon2 = coord2

    lat1, lon1 = radians(lat1), radians(lon1)
    lat2, lon2 = radians(lat2), radians(lon2)

    dlat = lat2 - lat1
    dlon = lon2 - lon1

    a = (
        sin(dlat / 2) ** 2
        + cos(lat1) * cos(lat2) * sin(dlon / 2) ** 2
    )

    c = 2 * atan2(sqrt(a), sqrt(1 - a))

    return EARTH_RADIUS_METRES * c


def metadata_signature(metadata):
    return json.dumps(
        metadata,
        sort_keys=True,
        ensure_ascii=False
    )


def make_station_id(state, station_name, metadata):
    identity_data = "|".join([
        normalize_text(state),
        normalize_text(station_name),
        normalize_text(metadata.get("district")),
        normalize_text(metadata.get("agency")),
        normalize_text(metadata.get("resource_id")),
        str(get_coordinates(metadata))
    ])

    digest = hashlib.sha256(
        identity_data.encode("utf-8")
    ).hexdigest()[:12].upper()

    state_prefix = re.sub(
        r"[^A-Z0-9]", "", state.upper()
    )[:3]

    return f"NWDP_{state_prefix}_{digest}"


# ============================================================
# LOAD CLASSIFICATION REPORT
# ============================================================

classification_lookup = {}

if CLASSIFICATION_FILE.exists():

    with open(CLASSIFICATION_FILE, "r", encoding="utf-8") as file:
        classification_report = json.load(file)

    for section_name, entries in classification_report.items():

        if not isinstance(entries, list):
            continue

        for entry in entries:

            if not isinstance(entry, dict):
                continue

            state = entry.get("state")
            station_name = entry.get("station_name")

            if not state or not station_name:
                continue

            key = (
                normalize_text(state),
                normalize_text(station_name)
            )

            classification_lookup.setdefault(key, [])

            for comparison in entry.get("comparisons", []):

                if not isinstance(comparison, dict):
                    continue

                classification_lookup[key].append({
                    "category": comparison.get(
                        "category", section_name
                    ),
                    "distance_metres": comparison.get(
                        "distance_metres"
                    ),
                    "district_differs": comparison.get(
                        "district_differs", False
                    ),
                    "agency_differs": comparison.get(
                        "agency_differs", False
                    )
                })

else:
    print("Warning: Classification report not found.")
    print("Continuing without classification comparison details.")


# ============================================================
# VALIDATE INPUT DIRECTORY
# ============================================================

if not INPUT_DIR.exists():
    raise FileNotFoundError(
        f"Metadata folder not found: {INPUT_DIR}"
    )

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# Only accept genuine state/UT metadata files.
# Ignore summary files and other JSON reports.

state_files = []

for file_path in sorted(INPUT_DIR.glob("*.json")):

    try:
        with open(file_path, "r", encoding="utf-8") as file:
            data = json.load(file)

        if (
            isinstance(data, dict)
            and isinstance(data.get("state"), str)
            and data.get("state").strip()
            and isinstance(data.get("stations"), list)
        ):
            state_files.append(file_path)

    except (json.JSONDecodeError, OSError):
        print(f"Skipping invalid JSON: {file_path.name}")


if not state_files:
    raise FileNotFoundError(
        f"No valid state metadata JSON files found in {INPUT_DIR}"
    )


# ============================================================
# PROCESS STATE FILES
# ============================================================

global_summary = Counter()
all_station_records = []

for state_file in state_files:

    with open(state_file, "r", encoding="utf-8") as file:
        state_data = json.load(file)

    state_name = state_data["state"]
    original_stations = state_data["stations"]

    # --------------------------------------------------------
    # GROUP BY NORMALIZED STATION NAME
    # --------------------------------------------------------

    station_groups = {}

    for station in original_stations:

        if not isinstance(station, dict):
            continue

        station_name = station.get("station_name")

        if not station_name:
            continue

        key = normalize_text(station_name)

        station_groups.setdefault(key, [])
        station_groups[key].append(station)

    resolved_stations = []

    # --------------------------------------------------------
    # PROCESS EACH STATION NAME
    # --------------------------------------------------------

    for station_key, group in station_groups.items():

        station_name = group[0].get("station_name")

        # Collect primary metadata and all metadata variants.
        candidates = []

        for station in group:

            primary = station.get("metadata", {})

            if isinstance(primary, dict) and primary:
                candidates.append(primary)

            variants = station.get("metadata_variants", [])

            if isinstance(variants, list):
                candidates.extend(
                    item for item in variants
                    if isinstance(item, dict)
                )

        # Remove only completely identical metadata records.
        unique_candidates = []
        seen_signatures = set()

        for candidate in candidates:

            signature = metadata_signature(candidate)

            if signature not in seen_signatures:
                seen_signatures.add(signature)
                unique_candidates.append(candidate)

        # Stable ordering makes the output reproducible.
        unique_candidates.sort(
            key=lambda item: (
                normalize_text(item.get("district")),
                normalize_text(item.get("agency")),
                normalize_text(item.get("resource_id")),
                get_coordinates(item) or (999, 999)
            )
        )

        # ----------------------------------------------------
        # BUILD STATION CANDIDATE CLUSTERS
        # ----------------------------------------------------

        clusters = []

        for candidate in unique_candidates:

            candidate_coord = get_coordinates(candidate)

            candidate_district = normalize_text(
                candidate.get("district")
            )

            candidate_agency = normalize_text(
                candidate.get("agency")
            )

            matching_cluster = None

            # Missing coordinates or missing district/agency:
            # keep this record separate.
            if (
                candidate_coord is not None
                and candidate_district
                and candidate_agency
            ):

                possible_matches = []

                for cluster in clusters:

                    # District must match.
                    if candidate_district != cluster["district"]:
                        continue

                    # Agency must match.
                    if candidate_agency != cluster["agency"]:
                        continue

                    # Every existing record must be within 1 km.
                    # This avoids merging records through a long
                    # chain of progressively distant coordinates.
                    distances = []

                    for existing in cluster["source_metadata"]:

                        existing_coord = get_coordinates(existing)

                        if existing_coord is None:
                            distances = []
                            break

                        distance = calculate_distance(
                            candidate_coord,
                            existing_coord
                        )

                        distances.append(distance)

                    if (
                        distances
                        and all(
                            distance <= DISTANCE_GROUP_METRES
                            for distance in distances
                        )
                    ):
                        possible_matches.append((
                            min(distances),
                            cluster
                        ))

                if possible_matches:
                    # Choose the closest eligible cluster.
                    possible_matches.sort(
                        key=lambda item: item[0]
                    )

                    matching_cluster = possible_matches[0][1]

            if matching_cluster is None:

                clusters.append({
                    "metadata": candidate,
                    "district": candidate_district,
                    "agency": candidate_agency,
                    "source_metadata": [candidate]
                })

            else:

                matching_cluster["source_metadata"].append(candidate)

        # ----------------------------------------------------
        # BUILD FINAL STATION ENTRIES
        # ----------------------------------------------------

        station_classifications = classification_lookup.get(
            (normalize_text(state_name), station_key),
            []
        )

        for cluster in clusters:

            representative = cluster["metadata"]
            source_records = cluster["source_metadata"]

            coordinates_missing = any(
                get_coordinates(item) is None
                for item in source_records
            )

            # Final statuses: no NEEDS_REVIEW status.
            if coordinates_missing:
                identity_status = "MISSING_COORDINATES"

            elif len(source_records) > 1:
                identity_status = "POSSIBLE_DUPLICATE_GROUP"

            else:
                identity_status = "SEPARATE_CANDIDATE"

            station_id = make_station_id(
                state_name,
                station_name,
                representative
            )

            resource_ids = sorted({
                item.get("resource_id")
                for item in source_records
                if item.get("resource_id")
            })

            resolved_entry = {
                "station_id": station_id,
                "station_name": station_name,
                "state": state_name,
                "metadata": representative,
                "resource_ids": resource_ids,
                "source_metadata_records": source_records,
                "identity_status": identity_status
            }

            resolved_stations.append(resolved_entry)

            all_station_records.append({
                "station_id": station_id,
                "state": state_name,
                "station_name": station_name,
                "district": representative.get("district"),
                "agency": representative.get("agency"),
                "latitude": representative.get("latitude"),
                "longitude": representative.get("longitude"),
                "identity_status": identity_status,
                "source_record_count": len(source_records),
                "classification_comparisons": station_classifications
            })

            global_summary[identity_status] += 1

    # --------------------------------------------------------
    # SAVE STATE JSON
    # --------------------------------------------------------

    output_state = {
        "state": state_name,
        "station_candidate_count": len(resolved_stations),
        "stations": resolved_stations
    }

    output_file = OUTPUT_DIR / state_file.name

    with open(output_file, "w", encoding="utf-8") as file:
        json.dump(
            output_state,
            file,
            indent=4,
            ensure_ascii=False
        )

    print(
        f"{state_name}: "
        f"{len(original_stations)} original station groups -> "
        f"{len(resolved_stations)} station candidates"
    )


# ============================================================
# SAVE IDENTITY REPORT
# ============================================================

identity_report = {
    "summary": {
        "total_state_files_processed": len(state_files),
        "total_station_candidates": len(all_station_records),
        "identity_status_counts": dict(global_summary),

        "final_identity_rules": {
            "same_name_same_district_same_agency_within_1000m":
                "Grouped into one station candidate",

            "different_district":
                "Kept as separate station candidates",

            "different_agency":
                "Kept as separate station candidates",

            "same_district_same_agency_over_1000m":
                "Kept as separate station candidates",

            "missing_or_invalid_coordinates":
                "Kept as separate candidates with MISSING_COORDINATES status"
        },

        "important_note": (
            "Generated station IDs are internal application IDs, "
            "not official NWDP station identifiers. "
            "Proximity-based grouping is provisional and does not "
            "independently prove physical station identity. "
            "All distinct source metadata records are preserved."
        )
    },

    "station_records": all_station_records
}

report_path = OUTPUT_DIR / "identity_review_report.json"

with open(report_path, "w", encoding="utf-8") as file:
    json.dump(
        identity_report,
        file,
        indent=4,
        ensure_ascii=False
    )


# ============================================================
# FINAL SUMMARY
# ============================================================

print("\n==========================================")
print("NWDP STATION IDENTITY RESOLUTION COMPLETED")
print("==========================================")

print("State files processed:", len(state_files))
print("Total station candidates:", len(all_station_records))

print("\nIdentity status counts:")

for status, count in global_summary.items():
    print(f"{status}: {count}")

print("\nOutput folder:", OUTPUT_DIR)
print("Report:", report_path.name)

print("\nOriginal metadata files were not modified.")
print("==========================================")
