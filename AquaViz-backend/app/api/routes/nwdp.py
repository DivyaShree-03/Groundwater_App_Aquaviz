import json
import math
from pathlib import Path

from fastapi import APIRouter, HTTPException, Query

from app.services.nwdp_cache import nwdp_cache
from app.services.kerala_storage_calculator import (
    kerala_storage_calculator,
)

router = APIRouter(
    prefix="/api/v1/nwdp",
    tags=["NWDP"],
)


# Location of the 36 state-wise metadata JSON files.
PROJECT_ROOT = Path(__file__).resolve().parents[3]
METADATA_DIR = PROJECT_ROOT / "resolved_nwdp_station_metadata"

# GeoJSON generated from Kerala_Blocks_Aquifer_SY.shp.
KERALA_GEOJSON_FILE = PROJECT_ROOT / "kerala_blocks.geojson"


def load_all_metadata():
    """
    Load the state-wise metadata JSON files.
    Metadata is read directly from disk, not from the cache.
    """
    metadata_files = sorted(METADATA_DIR.glob("*.json"))

    if not metadata_files:
        raise HTTPException(
            status_code=500,
            detail="No NWDP metadata files found.",
        )

    all_states = []

    for metadata_file in metadata_files:
        with metadata_file.open("r", encoding="utf-8") as file:
            state_data = json.load(file)

        all_states.append(state_data)

    return all_states


def get_state_metadata(state_name: str):
    """Find a state's metadata JSON using its actual state name."""
    all_states = load_all_metadata()

    for state_data in all_states:
        if state_data.get("state", "").casefold() == state_name.casefold():
            return state_data

    raise HTTPException(
        status_code=404,
        detail=f"Metadata not found for state: {state_name}",
    )


# --------------------------------------------------
# 1. STATES API
# --------------------------------------------------

@router.get("/states")
async def get_states():
    """Return all available states and UTs."""
    all_states = load_all_metadata()

    return {
        "source": "NWDP",
        "total_states": len(all_states),
        "states": [
            state_data.get("state")
            for state_data in all_states
        ],
    }


# --------------------------------------------------
# 2. STATION METADATA API
# --------------------------------------------------

@router.get("/stations/{state_name}")
async def get_station_metadata(state_name: str):
    """
    Return station metadata directly from the state's JSON file.
    This endpoint does not use the readings cache.
    """
    state_data = get_state_metadata(state_name)

    stations = []

    for station in state_data.get("stations", []):
        metadata = station.get("metadata") or {}

        stations.append({
            "id": station.get("station_id"),
            "station": station.get("station_name"),
            "state": station.get("state"),
            "district": metadata.get("district"),
            "lat": metadata.get("latitude"),
            "long": metadata.get("longitude"),
            "agency": metadata.get("agency"),
            "tehsil": metadata.get("tehsil"),
            "block": metadata.get("block"),
            "village": metadata.get("village"),
        })

    return {
        "source": "NWDP",
        "state": state_name,
        "total_stations": len(stations),
        "data": stations,
    }


# --------------------------------------------------
# 3. LATEST GROUNDWATER READINGS API
# --------------------------------------------------

@router.get("/readings/{state_name}")
async def get_latest_readings(state_name: str):
    """
    Return latest and previous cached groundwater readings
    for every station in the requested state.
    """

    # Validate that the state exists.
    state_data = get_state_metadata(state_name)
    actual_state_name = state_data.get("state")

    readings = await nwdp_cache.get_state_with_two_readings(
        actual_state_name
    )

    return readings


# --------------------------------------------------
# 4. STATE GROUNDWATER SUMMARY API
# --------------------------------------------------

@router.get("/summary/{state_name}")
async def get_state_summary(state_name: str):
    """
    Return station counts and latest groundwater statistics
    for the requested state.

    Statistics use valid GWL values between -50 and 1 metres,
    inclusive. Only the latest observation per station is used.
    """

    # Load metadata to get the actual state name and total stations.
    state_data = get_state_metadata(state_name)

    actual_state_name = state_data.get("state")
    total_stations = len(state_data.get("stations", []))

    # Retrieve existing observations from the in-memory cache.
    cached_stations = await nwdp_cache.get_station_observations(
        actual_state_name
    )

    stations_with_readings = 0
    valid_latest_gwl = []

    for station in cached_stations.values():

        readings = station.get("readings") or {}

        if not readings:
            continue

        # The station has at least one cached observation.
        stations_with_readings += 1

        # Select only the latest observation.
        latest_timestamp = max(readings.keys())
        gwl = readings[latest_timestamp]

        if gwl is None:
            continue

        try:
            gwl = float(gwl)
        except (TypeError, ValueError):
            continue

        # Exclude NaN, infinity and values outside the valid range.
        if not math.isfinite(gwl):
            continue

        if -50 <= gwl <= 1:
            valid_latest_gwl.append(gwl)

    # Calculate aggregate statistics.
    if valid_latest_gwl:
        average_gwl = round(
            sum(valid_latest_gwl) / len(valid_latest_gwl), 2
        )
        minimum_gwl = round(min(valid_latest_gwl), 2)
        maximum_gwl = round(max(valid_latest_gwl), 2)
    else:
        average_gwl = None
        minimum_gwl = None
        maximum_gwl = None

    stations_without_readings = max(
        0, total_stations - stations_with_readings
    )

    return {
        "source": "NWDP",
        "state": actual_state_name,
        "summary": {
            "total_stations": total_stations,
            "stations_with_readings": stations_with_readings,
            "stations_without_readings": stations_without_readings,
            "average": average_gwl,
            "minimum": minimum_gwl,
            "maximum": maximum_gwl,
        },
    }

# --------------------------------------------------
# 5. KERALA STORAGE CHANGE API
# --------------------------------------------------

@router.get("/kerala/storage-change")
async def get_kerala_storage_change(
    district: str | None = Query(
        default=None,
        description="Optional district filter, e.g. ERNAKULAM.",
    ),
):
    """
    Return block-level storage change for all accepted Kerala blocks.

    If district is supplied, return only blocks in that district.
    Calculation logic remains inside KeralaStorageCalculator.
    """
    results = await kerala_storage_calculator.calculate_block_storage(
        "Kerala"
    )

    if district is not None:
        district_filter = district.strip()

        if not district_filter:
            raise HTTPException(
                status_code=422,
                detail="District cannot be empty.",
            )

        results = [
            item
            for item in results
            if (item.get("district") or "").casefold()
            == district_filter.casefold()
        ]

    return {
        "state": "Kerala",
        "district": district.strip().upper() if district else None,
        "total_blocks": len(results),
        "data": results,
    }


# --------------------------------------------------
# 6. CACHE STATUS API
# --------------------------------------------------

@router.get("/status")
async def get_nwdp_status():
    """Return cache refresh information."""
    cache_status = await nwdp_cache.get_cache_status()

    return {
        "source": "NWDP",
        "cache": cache_status,
    }