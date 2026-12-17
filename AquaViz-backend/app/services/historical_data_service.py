
import asyncio
import json
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any
from collections import defaultdict #temp

from app.services.nwdp_client import (
    create_nwdp_client,
    fetch_historical_nwdp_readings,
)
from app.services.nwdp_collector import (
    METADATA_DIR,
    normalize_state_filename,
    parse_nwdp_timestamp,
)


HISTORY_WINDOW_DAYS = 90 


async def fetch_station_history(
    station: dict[str, Any],
    client,
) -> list[dict[str, Any]]:
    """
    Fetch historical groundwater readings for one station
    across all its NWDP resource IDs.
    """

    station_name = station["station_name"]
    resource_ids = station.get("resource_ids", [])

    all_observations = []

    for resource_id in resource_ids:

        try:
            records = await fetch_historical_nwdp_readings(
                client=client,
                resource_id=resource_id,
                station_name=station_name,
            )

            for record in records:

                timestamp = parse_nwdp_timestamp(
                    record.get("Data Acquisition Time")
                )

                if timestamp is None:
                    continue

                gwl = record.get(
                    "Groundwater Level Telemetry 6 Hourly (meter)"
                )

                if gwl is None:
                    continue

                try:
                    gwl = float(gwl)
                except (ValueError, TypeError):
                    continue

                all_observations.append({
                    "timestamp": timestamp,
                    "gwl": gwl,
                    "resource_id": resource_id,
                })

        except Exception as exc:
            print(
                f"History fetch failed for {station_name}, "
                f"resource {resource_id}: {exc}"
            )

    return all_observations


async def get_station_history(
    state_name: str,
    station_id: str,
) -> dict[str, Any]:
    """
    Retrieve the available groundwater observations for
    one station within the past 60 calendar days.
    """

    state_filename = normalize_state_filename(state_name)
    metadata_file = METADATA_DIR / f"{state_filename}.json"

    if not metadata_file.exists():
        raise FileNotFoundError(
            f"Metadata file not found: {metadata_file}"
        )

    with metadata_file.open("r", encoding="utf-8") as file:
        state_data = json.load(file)

    stations = state_data.get("stations", [])

    station = next(
        (
            item for item in stations
            if item.get("station_id") == station_id
        ),
        None,
    )

    if station is None:
        raise ValueError(
            f"Station '{station_id}' not found in {state_name}."
        )

    now = datetime.now()
    window_start = now - timedelta(days=HISTORY_WINDOW_DAYS)

    async with create_nwdp_client() as client:

        observations = await fetch_station_history(
            station=station,
            client=client,
        )

    filtered_observations = [
        item for item in observations
        if window_start <= item["timestamp"] <= now
    ]
    #temp strt
    timestamp_groups = defaultdict(list)

    for item in filtered_observations:
        timestamp_groups[item["timestamp"]].append(item)

    duplicate_timestamps = {
        timestamp: items
        for timestamp, items in timestamp_groups.items()
        if len(items) > 1
    }

    conflicting_duplicates = {
        timestamp: items
        for timestamp, items in duplicate_timestamps.items()
        if len({item["gwl"] for item in items}) > 1
    }

    print("\nRAW RESOURCE OVERLAP CHECK")
    print("--------------------------")
    print("Total duplicate timestamps:", len(duplicate_timestamps))
    print("Conflicting duplicate timestamps:", len(conflicting_duplicates))

    for timestamp, items in list(duplicate_timestamps.items())[:5]:
        print(f"\nTimestamp: {timestamp}")

        for item in items:
            print(
                f"  Resource: {item['resource_id']}, "
                f"GWL: {item['gwl']}"
            )
    #temp end


    # Remove duplicate observations when resources overlap.
    unique_observations = {}

    for item in filtered_observations:
        key = item["timestamp"]

        if key not in unique_observations:
            unique_observations[key] = item

    history = sorted(
        unique_observations.values(),
        key=lambda item: item["timestamp"],
    )

    return {
        "station_id": station_id,
        "station_name": station["station_name"],
        "state": state_name,
        "window_start": window_start.isoformat(),
        "window_end": now.isoformat(),
        "total_records": len(history),
        "data": [
            {
                "timestamp": item["timestamp"].isoformat(),
                "gwl": item["gwl"],
            }
            for item in history
        ],
    }
