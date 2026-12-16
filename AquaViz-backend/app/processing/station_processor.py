
from typing import Any


STATION_FIELDS = [
    "station_id",
    "station_name",
    "station_type",
    "latitude",
    "longitude",
    "agency",
    "state_name",
    "district_name",
    "station_status",
    "acquisition_mode",
    "tehsil",
    "block",
    "village",
    "well_type",
    "well_depth",
    "aquifer_type",
]


def extract_unique_stations(
    records: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Extract unique stations from normalized groundwater readings."""

    stations_by_id: dict[str, dict[str, Any]] = {}

    for record in records:
        station_id = record.get("station_id")

        if station_id is None or not str(station_id).strip():
            continue

        station_key = str(station_id).strip()

        if station_key not in stations_by_id:
            stations_by_id[station_key] = {
                field: record[field]
                for field in STATION_FIELDS
                if field in record
            }

    return list(stations_by_id.values())
