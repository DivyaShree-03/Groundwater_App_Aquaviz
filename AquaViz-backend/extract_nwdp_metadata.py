
import requests
import time
from collections import defaultdict
import json
import re
from pathlib import Path


BASE_URL = "https://nwdp.nwic.gov.in/api/3/action/datastore_search"


RESOURCES = {
    # STATES

    "Andhra Pradesh": [
        "0e97a298-62b4-444c-81d6-599264010ebd",
        "1c162dd4-5376-412a-bcaa-135eecdece94"
    ],

    "Arunachal Pradesh": [
        "6cb9710f-b898-401c-8f08-ed3955621c15"
    ],

    "Assam": [
        "c471dcb8-c968-45af-b69d-0e8fc0e1b3ee",
        "25063984-5c22-4bc2-8ab4-53d39a81b6e9"
    ],

    "Bihar": [
        "439e1ed2-80d1-4882-b40f-7c7207527000",
        "94975719-0754-4fc0-853d-435413e5b0ff"
    ],

    "Chhattisgarh": [
        "40c11a45-e4ca-46a6-9af7-497844bf5267",
        "8cc0fb84-642b-4384-99d0-5c71e7a3a978"
    ],

    "Goa": [
        "6a4a0630-f612-4d57-b340-51c151ab7562",
        "02044b1e-03da-4d3a-8137-85fb421621fc"
    ],

    "Gujarat": [
        "b496e769-a678-4948-bd91-de3894fb9471",
        "9f8ca997-e764-4503-9253-872a2d692aec"
    ],

    "Haryana": [
        "9cc4fd80-fbca-434e-95a7-ff9dc6136cb5",
        "3acd2cf9-e63c-4dbc-847b-5d66c13fb3c1"
    ],

    "Himachal Pradesh": [
        "71617437-48e3-4a7a-9cbf-b2f51aa6b9c0",
        "619aec0d-d2f4-4229-a941-4a5fb78a614c"
    ],

    "Jharkhand": [
        "49b2b4d2-6f98-4f33-8d4a-2ec9107ad401",
        "83339d36-e9b1-4734-8604-b5c5727e5e6e"
    ],

    "Karnataka": [
        "97fc90ea-7275-436d-8202-cfcfe089c7f8",
        "b9a76d29-078e-4551-8092-e22f0e60bb45"
    ],

    "Kerala": [
        "c471836e-83f8-4e02-a5a0-00c66c996843",
        "570f6e27-38e7-4cda-a855-ee63ed9c26bb"
    ],

    "Madhya Pradesh": [
        "348d9f65-9738-4d4a-be67-30746b72c05c",
        "ad5b97a5-9c42-443b-8069-e1c33875239c"
    ],

    "Maharashtra": [
        "7a821ef4-b73b-4243-9a42-4f1a6f300230",
        "53d52a41-1853-449a-b54c-566054a5ad58"
    ],

    "Manipur": [
        "5312af76-218f-4730-bdce-512fdf14a521"
    ],

    "Meghalaya": [
        "7a890114-3a0d-4809-a98b-f70d05df9449",
        "5839112c-afb1-472e-9326-6eaa23c9a12f"
    ],

    "Mizoram": [
        "700cf97e-79c1-4831-aad4-dc984cf20590"
    ],

    "Nagaland": [
        "d66c54d5-db07-4d24-a751-16443f884228",
        "a2b53e95-3611-489e-9468-5b44c1c6879a"
    ],

    "Odisha": [
        "41c4bba1-a67d-421d-941f-b59e1c7691cd",
        "7de68858-4e78-4a09-8a3a-c63c4a027eeb"
    ],

    "Punjab": [
        "8d6526d8-e33d-4401-bea1-e34d259d7070",
        "bb91daa1-98e5-4870-ba07-f93806c8dbea"
    ],

    "Rajasthan": [
        "931ff862-f13e-4754-83f9-55e0dc894f2d",
        "f33c4e60-7dbf-4b15-802a-ec8737cdd319"
    ],

    "Sikkim": [],

    "Tamil Nadu": [
        "6857c02f-c77e-4576-b349-3e45aacc1c21",
        "3bd0c6d5-dd9b-4c07-9c60-6410c1c6bd56"
    ],

    "Telangana": [
        "ce37832e-2783-423f-90e2-ab40eaa32ed1",
        "137d0a1c-8fe0-4bb1-97a8-983c28ec96db"
    ],

    "Tripura": [
        "cd023229-a909-4b92-b5e0-5b2f5a34f850",
        "4c9a3bb0-421f-4764-ba51-8d6f37cc9cbb"
    ],

    "Uttar Pradesh": [
        "31c66a49-e110-405d-bcf0-a0ea0d9c8b0c",
        "4805b4dc-2d3d-4440-bfbd-968d749493e2"
    ],

    "Uttarakhand": [
        "c5b266e7-a450-4a4d-8727-fc83f35c20c3",
        "6a5836fd-03e8-449c-908f-b98e1f7ffa10"
    ],

    "West Bengal": [
        "11bc08bf-67d9-46f8-9f9e-fc731e8aa548",
        "75641310-f255-4856-bbac-31306f464488"
    ],

    # UNION TERRITORIES

    "Andaman and Nicobar Islands": [],

    "Chandigarh": [
        "0e479a80-ec78-4771-b7f7-7ffaca8dc26a"
    ],

    "Dadra and Nagar Haveli and Daman and Diu": [],

    "Delhi": [
        "2a2d44ff-831c-4e44-a97e-3a7271e5a0de",
        "4fad50b3-1bce-43e0-a794-ffaf57d2a139"
    ],

    "Jammu and Kashmir": [
        "64f88a38-4f7d-4ae0-b316-8ffc4fdb48da"
    ],

    "Ladakh": [],

    "Lakshadweep": [],

    "Puducherry": [
        "380d1e4d-7271-4c0e-953e-fe53e7f848a5",
        "c234c878-5111-459c-b425-b3baa4a0c08c"
    ]
}


FIELDS = [
    "Station",
    "Agency",
    "State",
    "District",
    "Latitude",
    "Longitude",
    "Tehsil",
    "Block",
    "Village"
]


LIMIT = 32000
DELAY = 0.3

OUTPUT_DIR = Path("nwdp_station_metadata")

session = requests.Session()


# ==========================================
# HELPER FUNCTIONS
# ==========================================

def normalize(value):
    if value is None:
        return ""

    return str(value).strip().casefold()


def clean_value(value):
    if value is None:
        return None

    value = str(value).strip()

    if value in ("", "-", "null", "None"):
        return None

    return value


def normalize_coordinate(value):
    """
    Normalize coordinates for comparison.

    For example:
    11.95444300 and 11.954443
    are treated as identical.
    """
    value = clean_value(value)

    if value is None:
        return ""

    try:
        return round(float(value), 8)
    except (ValueError, TypeError):
        return normalize(value)


def state_filename(state_name):
    slug = re.sub(r"[^a-z0-9]+", "_", state_name.lower())
    return f"{slug}.json"


def create_station_metadata(record, resource_id):

    return {
        "station_name": clean_value(record.get("Station")),
        "agency": clean_value(record.get("Agency")),
        "state": clean_value(record.get("State")),
        "district": clean_value(record.get("District")),
        "latitude": clean_value(record.get("Latitude")),
        "longitude": clean_value(record.get("Longitude")),
        "tehsil": clean_value(record.get("Tehsil")),
        "block": clean_value(record.get("Block")),
        "village": clean_value(record.get("Village")),
        "resource_id": resource_id
    }


def metadata_signature(metadata):
    """
    Create a comparison signature using actual station details.

    resource_id and station_name are excluded:
    - resource_id identifies the dataset, not the station.
    - station_name is already used as the initial station key.
    """

    fields = [
        "agency",
        "state",
        "district",
        "latitude",
        "longitude",
        "tehsil",
        "block",
        "village"
    ]

    signature = []

    for field in fields:

        value = metadata.get(field)

        if field in ("latitude", "longitude"):
            value = normalize_coordinate(value)
        else:
            value = normalize(value)

        signature.append(value)

    return tuple(signature)


def add_metadata_variant(station, candidate_metadata):
    """
    Add metadata only when it differs from the primary metadata
    and from all previously recorded variants.
    """

    candidate_signature = metadata_signature(candidate_metadata)

    primary_signature = metadata_signature(station["metadata"])

    # Do not store the primary metadata again.
    if candidate_signature == primary_signature:
        return

    # Compare against already stored variants.
    existing_signatures = {
        metadata_signature(variant)
        for variant in station["metadata_variants"]
    }

    if candidate_signature not in existing_signatures:
        station["metadata_variants"].append(candidate_metadata)


def add_resource_id(station, resource_id):

    if resource_id not in station["resource_ids"]:
        station["resource_ids"].append(resource_id)


# ==========================================
# FETCH ONE RESOURCE
# ==========================================

def fetch_resource(state_name, resource_id):

    print(f"\nFetching: {state_name} | {resource_id}")

    offset = 0
    total_records = None

    # Unique station names within this resource.
    resource_stations = {}

    while True:

        params = {
            "resource_id": resource_id,
            "limit": LIMIT,
            "offset": offset,
            "fields": ",".join(FIELDS)
        }

        response = session.get(
            BASE_URL,
            params=params,
            timeout=120
        )

        response.raise_for_status()

        data = response.json()

        if not data.get("success"):
            raise RuntimeError("NWDP API returned success=false")

        result = data["result"]
        records = result.get("records", [])

        if total_records is None:
            total_records = result.get("total", 0)

        if not records:
            break

        for record in records:

            metadata = create_station_metadata(
                record,
                resource_id
            )

            station_name = metadata["station_name"]

            if not station_name:
                continue

            # Station name is the initial unique key.
            station_key = normalize(station_name)

            if station_key not in resource_stations:

                resource_stations[station_key] = {
                    "station_name": station_name,
                    "metadata": metadata,
                    "resource_ids": [resource_id],
                    "metadata_variants": []
                }

            else:

                station = resource_stations[station_key]

                add_resource_id(station, resource_id)

                # Preserve only genuinely different metadata.
                add_metadata_variant(station, metadata)

        offset += len(records)

        print(
            f"  Processed {offset:,}/{total_records:,} records"
            f" | Unique station names: {len(resource_stations):,}",
            end="\r"
        )

        if offset >= total_records:
            break

    print(
        f"\nCompleted: {state_name}"
        f" | Records: {total_records:,}"
        f" | Unique station names: {len(resource_stations):,}"
    )

    return resource_stations, total_records


# ==========================================
# MERGE RESOURCE RESULTS STATE-WISE
# ==========================================

def merge_stations(state_stations, resource_stations):

    for station_key, incoming in resource_stations.items():

        if station_key not in state_stations:

            state_stations[station_key] = incoming
            continue

        existing = state_stations[station_key]

        # Merge resource IDs.
        for resource_id in incoming["resource_ids"]:
            add_resource_id(existing, resource_id)

        # Compare incoming primary metadata with existing metadata.
        add_metadata_variant(
            existing,
            incoming["metadata"]
        )

        # Compare incoming variants as well.
        for metadata in incoming["metadata_variants"]:

            add_metadata_variant(
                existing,
                metadata
            )


# ==========================================
# SAVE STATE-WISE JSON FILES
# ==========================================

def save_state_files(state_stations):

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    for state_name, stations in state_stations.items():

        station_list = sorted(
            stations.values(),
            key=lambda item: normalize(item["station_name"])
        )

        output = {
            "state": state_name,
            "station_count": len(station_list),
            "stations": station_list
        }

        file_path = OUTPUT_DIR / state_filename(state_name)

        # "w" overwrites the previous JSON file.
        with open(file_path, "w", encoding="utf-8") as file:

            json.dump(
                output,
                file,
                indent=4,
                ensure_ascii=False
            )

        print(f"Saved: {file_path}")


# ==========================================
# MAIN
# ==========================================

def main():

    print("\n========== NWDP STATION METADATA EXTRACTION ==========")

    # Initialise all 36 states and UTs,
    # including those with no resources.
    state_stations = {
        state: {}
        for state in RESOURCES
    }

    resource_summary = {}

    for state_name, resource_ids in RESOURCES.items():

        if not resource_ids:

            print(f"\n{state_name}: No resource IDs configured.")
            continue

        for resource_id in resource_ids:

            try:

                resource_stations, total_records = fetch_resource(
                    state_name,
                    resource_id
                )

                merge_stations(
                    state_stations[state_name],
                    resource_stations
                )

                resource_summary[resource_id] = {
                    "state": state_name,
                    "status": "success",
                    "total_records": total_records,
                    "unique_station_names": len(resource_stations)
                }

            except Exception as error:

                print(
                    f"\nERROR: {state_name} | {resource_id}"
                )

                print(error)

                resource_summary[resource_id] = {
                    "state": state_name,
                    "status": "failed",
                    "error": str(error)
                }

            time.sleep(DELAY)

    # Save all 36 state/UT files.
    save_state_files(state_stations)

    # State-wise summary.
    state_summary = {
        state: len(stations)
        for state, stations in state_stations.items()
    }

    total_unique_names = sum(state_summary.values())

    summary = {
        "total_states_and_uts": len(RESOURCES),
        "total_unique_station_names": total_unique_names,
        "state_wise_counts": state_summary,
        "resource_summary": resource_summary
    }

    summary_path = OUTPUT_DIR / "metadata_summary.json"

    with open(summary_path, "w", encoding="utf-8") as file:

        json.dump(
            summary,
            file,
            indent=4,
            ensure_ascii=False
        )

    print("\n========== FINAL METADATA SUMMARY ==========")

    for state, count in state_summary.items():
        print(f"{state:<45} {count:,}")

    print("\nTOTAL UNIQUE STATION NAMES:", total_unique_names)

    failed = [
        resource_id
        for resource_id, details in resource_summary.items()
        if details["status"] == "failed"
    ]

    print("\nFailed resources:", len(failed))

    if failed:
        for resource_id in failed:
            print(" -", resource_id)

    print("\nMetadata extraction completed.")
    print("Output folder:", OUTPUT_DIR.resolve())


if __name__ == "__main__":
    main()
