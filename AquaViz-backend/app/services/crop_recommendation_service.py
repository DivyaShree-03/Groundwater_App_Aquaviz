
import json
import math
from datetime import datetime, timedelta
from pathlib import Path
from statistics import median
from typing import Any

from crop_guidance import InputError, recommend_crops

from app.services.nwdp_cache import nwdp_cache
from app.services.nwdp_collector import (
    METADATA_DIR,
    normalize_state_filename,
)


# --------------------------------------------------
# CONFIGURATION
# --------------------------------------------------

MIN_VALID_GWL_M = -50.0
MAX_VALID_GWL_M = 1.0

# Do not use readings older than this for crop recommendations.
MAX_READING_AGE_DAYS = 30


# --------------------------------------------------
# LOCATION AND METADATA
# --------------------------------------------------

def load_state_metadata(state_name: str) -> dict[str, Any]:
    """
    Load station metadata for the selected state.
    """

    state_filename = normalize_state_filename(state_name)
    metadata_file = METADATA_DIR / f"{state_filename}.json"

    if not metadata_file.exists():
        raise FileNotFoundError(
            f"Station metadata not found for state: {state_name}"
        )

    with metadata_file.open("r", encoding="utf-8") as file:
        return json.load(file)


def get_district_stations(
    state_data: dict[str, Any],
    district: str,
) -> list[dict[str, Any]]:
    """
    Find all stations belonging to the selected district.
    """

    matching_stations = []

    for station in state_data.get("stations", []):
        metadata = station.get("metadata") or {}

        stored_district = str(
            metadata.get("district") or ""
        ).strip()

        if (
            stored_district.casefold()
            == district.strip().casefold()
        ):
            station_id = station.get("station_id")

            if station_id:
                matching_stations.append(station)

    if not matching_stations:
        raise ValueError(
            f"No NWDP stations found for district '{district}'."
        )

    return matching_stations


# --------------------------------------------------
# LATEST READING VALIDATION
# --------------------------------------------------

def parse_reading_timestamp(value: str) -> datetime:
    """
    Parse the timestamp stored in the NWDP observation cache.
    """

    return datetime.fromisoformat(value)


def is_valid_groundwater_reading(gwl: Any) -> bool:
    """
    Accept only finite groundwater values within
    AquaViz's configured range of -50 m to +1 m.
    """

    try:
        value = float(gwl)
    except (TypeError, ValueError):
        return False

    return (
        math.isfinite(value)
        and MIN_VALID_GWL_M <= value <= MAX_VALID_GWL_M
    )


# --------------------------------------------------
# DISTRICT GROUNDWATER AGGREGATION
# --------------------------------------------------

async def get_district_groundwater_summary(
    state_name: str,
    district: str,
) -> dict[str, Any]:
    """
    Retrieve the latest cached reading from every matching
    district station and calculate the district median.

    No additional NWDP requests are triggered here.
    """

    # Load station metadata.
    state_data = load_state_metadata(state_name)

    # Use the canonical state name stored in metadata.
    canonical_state = state_data.get("state") or state_name

    # Find stations belonging to the selected district.
    district_stations = get_district_stations(
        state_data=state_data,
        district=district,
    )

    district_station_ids = {
        station["station_id"]: station
        for station in district_stations
    }

    # Retrieve the existing in-memory latest-reading cache.
    cached_readings = await nwdp_cache.get_state(
        canonical_state
    )

    now = datetime.now()
    minimum_timestamp = now - timedelta(
        days=MAX_READING_AGE_DAYS
    )

    valid_station_readings = []
    excluded_stale_count = 0
    excluded_invalid_count = 0

    for reading in cached_readings:

        station_id = reading.get("id")

        # Ignore stations outside the selected district.
        if station_id not in district_station_ids:
            continue

        gwl = reading.get("gwl")
        timestamp_value = reading.get("timestamp")

        # Validate groundwater value.
        if not is_valid_groundwater_reading(gwl):
            excluded_invalid_count += 1
            continue

        # Validate timestamp.
        try:
            timestamp = parse_reading_timestamp(
                timestamp_value
            )
        except (ValueError, TypeError):
            excluded_invalid_count += 1
            continue

        # Handle timezone-aware timestamps safely.
        comparison_now = now

        if timestamp.tzinfo is not None:
            comparison_now = now.astimezone(timestamp.tzinfo)

        minimum_allowed_timestamp = (
            comparison_now - timedelta(
                days=MAX_READING_AGE_DAYS
            )
        )

        if timestamp > comparison_now:
            excluded_invalid_count += 1
            continue

        if timestamp < minimum_allowed_timestamp:
            excluded_stale_count += 1
            continue

        valid_station_readings.append({
            "station_id": station_id,
            "station_name": reading.get("station"),
            "gwl": float(gwl),
            "timestamp": timestamp.isoformat(),
        })

    if not valid_station_readings:
        raise ValueError(
            "No valid and recent groundwater readings are available "
            f"for {district}, {canonical_state}. "
            "Please try again after the NWDP cache has been refreshed."
        )

    # Calculate the median of the latest readings.
    district_median = median(
        item["gwl"]
        for item in valid_station_readings
    )

    latest_timestamp = max(
        item["timestamp"]
        for item in valid_station_readings
    )

    return {
        "state": canonical_state,
        "district": district,
        "groundwater_level_m": district_median,
        "aggregation_method": "median",
        "total_district_stations": len(district_station_ids),
        "stations_used": len(valid_station_readings),
        "stations_excluded_stale": excluded_stale_count,
        "stations_excluded_invalid": excluded_invalid_count,
        "latest_reading_timestamp": latest_timestamp,
        "maximum_reading_age_days": MAX_READING_AGE_DAYS,
        "station_readings": valid_station_readings,
    }


# --------------------------------------------------
# CROP RECOMMENDATION SERVICE
# --------------------------------------------------

async def generate_crop_recommendations(
    state_name: str,
    district: str,
    month: int | str,
) -> dict[str, Any]:
    """
    Generate crop recommendations using the district's
    latest valid groundwater readings.
    """

    # 1. Obtain district groundwater summary.
    groundwater_summary = await get_district_groundwater_summary(
        state_name=state_name,
        district=district,
    )

    groundwater_level = groundwater_summary[
        "groundwater_level_m"
    ]

    # 2. Run the rule-based crop guidance engine.
    try:
        crop_result = recommend_crops(
            gwl=groundwater_level,
            month=month,
        )

    except InputError:
        raise

    # 3. Return recommendations with groundwater source details.
    return {
        "source": "NWDP",
        "state": groundwater_summary["state"],
        "district": groundwater_summary["district"],
        "groundwater_summary": groundwater_summary,
        "crop_recommendations": crop_result,
    }
