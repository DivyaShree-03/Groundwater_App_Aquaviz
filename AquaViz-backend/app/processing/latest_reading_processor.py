
from datetime import datetime
from typing import Any


def _parse_observed_at(value: Any) -> datetime | None:
    """Parse an ISO observation timestamp safely."""
    if not isinstance(value, str) or not value.strip():
        return None

    try:
        return datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    except ValueError:
        return None


def get_latest_readings_per_station(
    records: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """
    Return the latest valid observation for each station.

    Input records must use AquaViz field names.
    The original observation timestamp is preserved as observed_at.
    """
    latest_by_station: dict[str, dict[str, Any]] = {}
    latest_times: dict[str, datetime] = {}

    for record in records:
        station_id = record.get("station_id")
        observed_at = _parse_observed_at(record.get("observed_at"))

        if station_id is None or not str(station_id).strip():
            continue

        if observed_at is None:
            continue

        station_key = str(station_id).strip()

        current_time = latest_times.get(station_key)

        if current_time is None or observed_at > current_time:
            latest_by_station[station_key] = record
            latest_times[station_key] = observed_at

    return list(latest_by_station.values())
