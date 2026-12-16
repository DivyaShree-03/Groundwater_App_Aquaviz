
import json
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

from app.services.forecast_cache import get_cached_station_history
from app.services.nwdp_collector import (
    METADATA_DIR,
    normalize_state_filename,
)
from app.services.persistence_forecaster import forecast_7_day


def resolve_station(
    state_name: str,
    district: str,
    station_name: str,
) -> dict[str, Any]:
    """
    Resolve the internally generated station ID using
    the state, district and station name selected by FE.
    """

    state_filename = normalize_state_filename(state_name)
    metadata_file = METADATA_DIR / f"{state_filename}.json"

    if not metadata_file.exists():
        raise FileNotFoundError(
            f"Metadata not found for state: {state_name}"
        )

    with metadata_file.open("r", encoding="utf-8") as file:
        state_data = json.load(file)

    matches = []

    for station in state_data.get("stations", []):
        metadata = station.get("metadata") or {}

        stored_district = str(
            metadata.get("district") or ""
        ).strip()

        stored_station_name = str(
            station.get("station_name") or ""
        ).strip()

        if (
            stored_district.casefold() == district.strip().casefold()
            and stored_station_name.casefold() == station_name.strip().casefold()
        ):
            matches.append(station)

    if not matches:
        raise ValueError(
            "No station found matching the supplied state, "
            "district and station name."
        )

    if len(matches) > 1:
        raise ValueError(
            "Multiple stations match the supplied details. "
            "Station identification is ambiguous."
        )

    return matches[0]


def parse_timestamp(value: str) -> datetime:
    return datetime.fromisoformat(value)


async def generate_7_day_forecast(
    state_name: str,
    district: str,
    station_name: str,
) -> dict[str, Any]:

    # Resolve the internally generated station ID.
    station = resolve_station(
        state_name=state_name,
        district=district,
        station_name=station_name,
    )

    station_id = station["station_id"]

    # Retrieve the shared 60-day history.
    history = await get_cached_station_history(
        state_name=state_name,
        station_id=station_id,
    )

    observations = history.get("data", [])

    if not observations:
        raise ValueError(
            "No groundwater observations are available for this station."
        )

    # Identify valid observations.
    valid_observations = []

    for item in observations:
        try:
            timestamp = parse_timestamp(item["timestamp"])
            gwl = float(item["gwl"])

            if not (-500 <= gwl <= 500):
                continue

            valid_observations.append({
                "timestamp": timestamp,
                "gwl": gwl,
            })

        except (ValueError, TypeError, KeyError):
            continue

    if not valid_observations:
        raise ValueError(
            "No valid groundwater observations are available."
        )

    # Find the latest valid observation.
    latest_observation = max(
        valid_observations,
        key=lambda item: item["timestamp"],
    )

    latest_timestamp = latest_observation["timestamp"]
    latest_gwl = latest_observation["gwl"]

    # Filter observations to the latest 7-day window.
    window_start = latest_timestamp - timedelta(days=7)

    last_7_days = [
        item
        for item in valid_observations
        if window_start <= item["timestamp"] <= latest_timestamp
    ]

    # Group readings by calendar date.
    daily_readings = {}

    for item in last_7_days:
        date_key = item["timestamp"].date()

        daily_readings.setdefault(date_key, []).append(
            item["gwl"]
        )

    # Calculate the mean of available readings for each day.
    daily_actual_data = []

    for date_key, readings in sorted(daily_readings.items()):
        daily_mean = sum(readings) / len(readings)

        daily_actual_data.append({
            "date": date_key.isoformat(),
            "gwl": round(daily_mean, 3),
            "readings_count": len(readings),
        })

    # Generate the day-7 persistence forecast.
    forecast = forecast_7_day(
        latest_groundwater_level_m=latest_gwl
    )

    forecast_timestamp = latest_timestamp + timedelta(days=7)

    return {
        "station_id": station_id,
        "station_name": history["station_name"],
        "district": district,
        "state": state_name,
        "forecast_type": "7_day",
        "actual_data": daily_actual_data,
        "latest_observation": {
            "timestamp": latest_timestamp.isoformat(),
            "groundwater_level_m": latest_gwl,
        },
        "forecast": {
            **forecast,
            "forecast_timestamp": forecast_timestamp.isoformat(),
        },
    }
