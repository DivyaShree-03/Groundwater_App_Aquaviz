
import json
import zipfile
from pathlib import Path

import geopandas as gpd
import pandas as pd


# --------------------------------------------------
# 1. Paths
# --------------------------------------------------

ROOT = Path(__file__).resolve().parent.parent

STATION_FILE = (
    ROOT / "resolved_nwdp_station_metadata" / "kerala.json"
)

AUDIT_FILE = (
    ROOT / "audit_reports" / "kerala_station_block_audit.csv"
)

ZIP_FILE = ROOT / "Kerala_Blocks_Aquifer_SY.zip"

EXTRACT_DIR = ROOT / "temp_kerala_blocks"

OUTPUT_DIR = ROOT / "kerala_final_mapping"

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)


# --------------------------------------------------
# 2. Manual nearest-block assignments
# --------------------------------------------------

MANUAL_ASSIGNMENTS = {
    "NWDP_KER_F9FFC528D855": {
        "block_id": "KL061000",
        "block_name": "SASTHAMKOTTA",
        "block_district": "KOLLAM",
    },
    "NWDP_KER_2A87EBF6020D": {
        "block_id": "KL090900",
        "block_name": "PERUMPADAPPU",
        "block_district": "MALAPPURAM",
    },
    "NWDP_KER_949D520B189E": {
        "block_id": "KL090400",
        "block_name": "KUTTIPPURAM",
        "block_district": "MALAPPURAM",
    },
}


# --------------------------------------------------
# 3. Load original station metadata
# --------------------------------------------------

with open(STATION_FILE, "r", encoding="utf-8") as f:
    station_data = json.load(f)

stations = station_data["stations"]

print("Total source stations:", len(stations))


# --------------------------------------------------
# 4. Load latest district-constrained audit
# --------------------------------------------------

audit = pd.read_csv(AUDIT_FILE)

if audit["station_id"].duplicated().any():
    duplicates = audit[
        audit["station_id"].duplicated(keep=False)
    ]["station_id"].unique().tolist()

    raise ValueError(
        f"Duplicate station IDs in audit CSV: {duplicates}"
    )

audit_lookup = audit.set_index("station_id").to_dict("index")


# --------------------------------------------------
# 5. Load block shapefile and prepare block properties
# --------------------------------------------------

EXTRACT_DIR.mkdir(exist_ok=True)

with zipfile.ZipFile(ZIP_FILE, "r") as z:
    z.extractall(EXTRACT_DIR)

shapefile = next(EXTRACT_DIR.rglob("*.shp"))

blocks = gpd.read_file(shapefile)

required_columns = [
    "Code_for_J",
    "Unit_Name",
    "District",
    "Spec_Yield",
    "geometry",
]

missing = [
    column for column in required_columns
    if column not in blocks.columns
]

if missing:
    raise ValueError(
        f"Missing shapefile columns: {missing}"
    )

if blocks.crs is None:
    raise ValueError("Block shapefile has no CRS defined.")

blocks["Code_for_J"] = (
    blocks["Code_for_J"].astype(str).str.strip()
)

# Calculate geometry-based area in a projected CRS.
blocks_metric = blocks.to_crs("EPSG:32643")

blocks["block_area_m2"] = blocks_metric.geometry.area
blocks["block_area_km2"] = blocks["block_area_m2"] / 1_000_000

block_lookup = {}

for _, block in blocks.iterrows():

    block_id = block["Code_for_J"]

    if block_id in block_lookup:
        raise ValueError(
            f"Duplicate block ID in shapefile: {block_id}"
        )

    block_lookup[block_id] = {
        "block_name": block["Unit_Name"],
        "block_district": block["District"],
        "specific_yield": float(block["Spec_Yield"]),
        "block_area_km2": float(block["block_area_km2"]),
        "block_area_m2": float(block["block_area_m2"]),
    }

print("Total block polygons:", len(blocks))
print("Block properties loaded successfully.")


# --------------------------------------------------
# 6. Create final station-to-block mapping
# --------------------------------------------------

final_records = []

for station in stations:

    station_id = station.get("station_id")
    metadata = station.get("metadata") or {}

    audit_record = audit_lookup.get(station_id)

    if audit_record is None:
        raise ValueError(
            f"Station missing from audit CSV: {station_id}"
        )

    # Original NWDP district is always preserved.
    metadata_district = metadata.get("district")

    block_id = None
    block_name = None
    block_district = None
    specific_yield = None
    block_area_km2 = None
    block_area_m2 = None

    mapping_status = "UNMAPPED"

    # Case 1: Manually assigned nearest block.
    if station_id in MANUAL_ASSIGNMENTS:

        assignment = MANUAL_ASSIGNMENTS[station_id]

        block_id = assignment["block_id"]
        mapping_status = "MANUAL_NEAREST_BLOCK"

    # Case 2: Existing district-constrained match.
    elif (
        pd.notna(audit_record.get("block_id"))
        and audit_record.get("district_match") == True
    ):

        block_id = str(audit_record["block_id"]).strip()
        mapping_status = "MAPPED"

    # Case 3: No block assignment.
    else:
        mapping_status = audit_record.get(
            "match_method", "UNMAPPED"
        )

    # Retrieve authoritative block details from shapefile.
    if block_id is not None:

        if block_id not in block_lookup:
            raise ValueError(
                f"Block ID not found in shapefile: {block_id}"
            )

        block_info = block_lookup[block_id]

        block_name = block_info["block_name"]
        block_district = block_info["block_district"]
        specific_yield = block_info["specific_yield"]
        block_area_km2 = block_info["block_area_km2"]
        block_area_m2 = block_info["block_area_m2"]

        # Validate manual assignment details.
        if station_id in MANUAL_ASSIGNMENTS:
            expected = MANUAL_ASSIGNMENTS[station_id]

            if (
                block_name != expected["block_name"]
                or block_district != expected["block_district"]
            ):
                raise ValueError(
                    f"Manual assignment mismatch for {station_id}"
                )

    record = {
        "station_id": station_id,
        "station_name": station.get("station_name"),
        "agency": metadata.get("agency"),
        "metadata_district": metadata_district,
        "latitude": metadata.get("latitude"),
        "longitude": metadata.get("longitude"),
        "block_id": block_id,
        "block_name": block_name,
        "block_district": block_district,
        "specific_yield": specific_yield,
        "block_area_km2": block_area_km2,
        "block_area_m2": block_area_m2,
        "mapping_status": mapping_status,
    }

    final_records.append(record)


# --------------------------------------------------
# 7. Validate final mapping
# --------------------------------------------------

final_df = pd.DataFrame(final_records)

if final_df["station_id"].duplicated().any():
    raise ValueError("Duplicate station IDs in final mapping.")

if len(final_records) != len(stations):
    raise ValueError("Station count mismatch.")

mapped_count = int(final_df["block_id"].notna().sum())
unmapped_count = len(final_df) - mapped_count

manual_count = int(
    (final_df["mapping_status"] == "MANUAL_NEAREST_BLOCK").sum()
)

regular_count = int(
    (final_df["mapping_status"] == "MAPPED").sum()
)

if manual_count != 3:
    raise ValueError(
        f"Expected 3 manual assignments, found {manual_count}"
    )

if mapped_count != regular_count + manual_count:
    raise ValueError("Mapped station count validation failed.")


# --------------------------------------------------
# 8. Export JSON
# --------------------------------------------------

json_output = OUTPUT_DIR / "kerala_station_block_mapping.json"

json_data = {
    "state": "KERALA",
    "total_stations": len(final_records),
    "mapped_stations": mapped_count,
    "unmapped_stations": unmapped_count,
    "stations": final_records,
}

with open(json_output, "w", encoding="utf-8") as f:
    json.dump(
        json_data,
        f,
        indent=4,
        ensure_ascii=False,
        allow_nan=False,
    )


# --------------------------------------------------
# 9. Export CSV
# --------------------------------------------------

csv_output = OUTPUT_DIR / "kerala_station_block_mapping.csv"

final_df.to_csv(csv_output, index=False)


# --------------------------------------------------
# 10. Print summary
# --------------------------------------------------

print("\n========== FINAL MAPPING SUMMARY ==========")

print("Total stations:", len(final_records))
print("Regular block matches:", regular_count)
print("Manual nearest-block assignments:", manual_count)
print("Total mapped stations:", mapped_count)
print("Unmapped stations:", unmapped_count)

print("\nMapping status:")
print(final_df["mapping_status"].value_counts(dropna=False))

print("\nJSON file:")
print(json_output)

print("\nCSV file:")
print(csv_output)

print("\nFinal mapping generated successfully.")
