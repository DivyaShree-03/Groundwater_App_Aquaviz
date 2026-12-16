
import asyncio
import json
import re
from datetime import datetime
from pathlib import Path
from typing import Any

from app.services.nwdp_client import (
    create_nwdp_client,
    fetch_latest_nwdp_readings,
)


METADATA_DIR = (
    Path(__file__).resolve().parents[2]
    / "resolved_nwdp_station_metadata"
)

TIMESTAMP_FORMAT = "%d-%m-%Y %H:%M"


def normalize_state_filename(state_name: str) -> str:
    """Convert a state name into its metadata JSON filename."""

    return re.sub(
        r"[^a-z0-9]+",
        "_",
        state_name.strip().lower()
    ).strip("_")


def parse_nwdp_timestamp(value: str | None) -> datetime | None:
    """Convert NWDP acquisition time into a datetime object."""

    if not value:
        return None

    try:
        return datetime.strptime(value.strip(), TIMESTAMP_FORMAT)
    except (ValueError, AttributeError):
        return None


async def fetch_station_latest_reading(
    client,
    station: dict[str, Any],
) -> dict[str, Any]:

    observations = []
    errors = []

    station_name = station["station_name"]

    for resource_id in station.get("resource_ids", []):

        try:
            records = await fetch_latest_nwdp_readings(
                client=client,
                resource_id=resource_id,
                station_name=station_name,
            )

            for record in records:

                timestamp = parse_nwdp_timestamp(
                    record.get("Data Acquisition Time")
                )

                if timestamp is None:
                    errors.append(
                        f"Invalid timestamp in resource {resource_id}"
                    )
                    continue

                observations.append({
                    "record": record,
                    "timestamp": timestamp,
                })

        except Exception as exc:
            errors.append(
                f"Resource {resource_id}: {str(exc)}"
            )

    # Sort all candidate observations by actual acquisition time.
    observations.sort(
        key=lambda item: item["timestamp"],
        reverse=True,
    )

    # Retain the two newest observations.
    latest_two = observations[:2]

    latest_record = (
        latest_two[0]["record"]
        if latest_two
        else None
    )

    result = {
        "station_id": station["station_id"],
        "station_name": station_name,
        "state": station.get("state"),
        "metadata": station.get("metadata", {}),

        # Preserve the existing field used by the refresher/cache.
        "reading": latest_record,

        # New field containing up to two newest observations.
        "latest_two_readings": latest_two,

        "errors": errors,
    }

    return result


async def collect_state_readings(
    state_name: str,
    worker_limit: asyncio.Semaphore,
) -> dict[str, Any]:

    state_filename = normalize_state_filename(state_name)
    metadata_file = METADATA_DIR / f"{state_filename}.json"

    if not metadata_file.exists():
        raise FileNotFoundError(
            f"Metadata file not found: {metadata_file}"
        )

    with metadata_file.open("r", encoding="utf-8") as file:
        state_data = json.load(file)

    stations = state_data.get("stations", [])

    async with create_nwdp_client() as client:

        async def collect_one(station):
            async with worker_limit:
                return await fetch_station_latest_reading(
                    client,
                    station,
                )

        tasks = [
            collect_one(station)
            for station in stations
        ]

        results = await asyncio.gather(
            *tasks,
            return_exceptions=True,
        )

    station_results = []
    failed_stations = []

    for station, result in zip(stations, results):

        if isinstance(result, Exception):
            failed_stations.append({
                "station_id": station.get("station_id"),
                "station_name": station.get("station_name"),
                "error": str(result),
            })
        else:
            station_results.append(result)

    successful_readings = sum(
        1 for item in station_results
        if item["reading"] is not None
    )

    return {
        "state": state_data.get("state", state_name),
        "total_stations": len(stations),
        "processed_stations": len(station_results),
        "successful_readings": successful_readings,
        "stations_without_readings": (
            len(station_results) - successful_readings
        ),
        "failed_stations": failed_stations,
        "data": station_results,
        "refreshed_at": datetime.now().isoformat(),
    }
