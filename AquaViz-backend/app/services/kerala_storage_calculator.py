import json
import logging
from collections import defaultdict
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

from app.services.nwdp_cache import nwdp_cache

logger = logging.getLogger(__name__)

# Project paths
PROJECT_ROOT = Path(__file__).resolve().parents[2]

MAPPING_FILE = (
    PROJECT_ROOT
    / "kerala_final_mapping"
    / "kerala_station_block_mapping.json"
)

# A station's latest and previous observations must be no more than
# seven days apart to be used in the block-level calculation.
MAX_OBSERVATION_GAP = timedelta(days=7)


class KeralaStorageCalculator:
    """
    Calculates block-level groundwater storage change.

    ΔS = Mean(Δh) × (Specific Yield / 100) × Block Area

    Specific yield is stored as a percentage in the mapping file.
    The latest two valid observations are selected independently
    for each station.
    """

    def __init__(self):
        self.station_mapping = self._load_mapping()

    # ---------------------------------------------------------
    # 1. LOAD STATION-TO-BLOCK MAPPING
    # ---------------------------------------------------------

    def _load_mapping(self) -> dict:
        if not MAPPING_FILE.exists():
            raise FileNotFoundError(
                f"Station mapping file not found: {MAPPING_FILE}"
            )

        with open(MAPPING_FILE, "r", encoding="utf-8") as file:
            mapping_data = json.load(file)

        mapping = {}

        # Supports a JSON list of station records, or a dictionary
        # containing a station list.
        if isinstance(mapping_data, list):
            stations = mapping_data
        elif isinstance(mapping_data, dict):
            stations = mapping_data.get("stations", [])
        else:
            raise ValueError("Unexpected station mapping JSON format.")

        for station in stations:
            station_id = station.get("station_id")
            if station_id:
                mapping[str(station_id)] = station

        logger.info("Loaded mapping for %s stations.", len(mapping))
        return mapping

    # ---------------------------------------------------------
    # 2. PARSE OBSERVATION TIMESTAMP
    # ---------------------------------------------------------

    @staticmethod
    def _parse_timestamp(value: Any):
        if isinstance(value, datetime):
            return value

        if not value:
            return None

        value = str(value).strip()

        try:
            return datetime.fromisoformat(value)
        except ValueError:
            pass

        for fmt in (
            "%d-%m-%Y %H:%M",
            "%Y-%m-%d %H:%M:%S",
            "%Y-%m-%d %H:%M",
        ):
            try:
                return datetime.strptime(value, fmt)
            except ValueError:
                continue

        return None

    # ---------------------------------------------------------
    # 3. EXTRACT GROUNDWATER LEVEL
    # ---------------------------------------------------------

    @staticmethod
    def _extract_gwl(record: Any):
        """
        Extract GWL from the current cache format (a scalar string
        or number), while retaining support for dictionary records.
        """
        if not isinstance(record, dict):
            try:
                value = float(record)
                if value == value and abs(value) != float("inf"):
                    return value
            except (TypeError, ValueError):
                return None
            return None

        possible_keys = (
            "gwl",
            "Groundwater Level Telemetry 6 Hourly (meter)",
            "GWL",
            "groundwater_level",
            "water_level",
            "data_value",
            "Data Value",
            "value",
        )

        for key in possible_keys:
            if key in record:
                try:
                    value = float(record[key])
                    if value == value and abs(value) != float("inf"):
                        return value
                except (TypeError, ValueError):
                    continue

        return None

    # ---------------------------------------------------------
    # 4. VALIDATE AND CALCULATE STATION-LEVEL CHANGE
    # ---------------------------------------------------------

    def _calculate_station_change(self, station):
        readings = station.get("readings", {})

        if not isinstance(readings, dict) or len(readings) < 2:
            return {
                "valid": False,
                "reason": "INSUFFICIENT_VALID_OBSERVATIONS",
                "available_observations": [],
            }

        observations = []

        for timestamp, record in readings.items():
            parsed_timestamp = self._parse_timestamp(timestamp)
            if parsed_timestamp is None:
                continue

            gwl = self._extract_gwl(record)
            if gwl is None:
                continue

            if not (-50 <= gwl <= 1):
                continue

            observations.append({
                "timestamp": parsed_timestamp,
                "gwl_m": gwl,
            })

        # Sort newest first and use the latest two valid observations.
        observations.sort(
            key=lambda item: item["timestamp"],
            reverse=True,
        )

        if len(observations) < 2:
            return {
                "valid": False,
                "reason": "INSUFFICIENT_VALID_OBSERVATIONS",
                "available_observations": [
                    {
                        "timestamp": item["timestamp"].isoformat(sep=" "),
                        "gwl_m": item["gwl_m"],
                    }
                    for item in observations
                ],
            }

        latest = observations[0]
        previous = observations[1]
        observation_gap = latest["timestamp"] - previous["timestamp"]

        station_details = {
            "previous_observation": {
                "timestamp": previous["timestamp"].isoformat(sep=" "),
                "gwl_m": previous["gwl_m"],
            },
            "latest_observation": {
                "timestamp": latest["timestamp"].isoformat(sep=" "),
                "gwl_m": latest["gwl_m"],
            },
            "observation_gap_days": round(
                observation_gap.total_seconds() / 86400, 3
            ),
        }

        # Exclude only when the gap is greater than seven days.
        # A gap of exactly seven days is permitted.
        if observation_gap > MAX_OBSERVATION_GAP:
            return {
                "valid": False,
                "reason": "LARGE_OBSERVATION_GAP",
                **station_details,
            }

        # Positive: water level rises. Negative: water level falls.
        delta_h = latest["gwl_m"] - previous["gwl_m"]

        return {
            "valid": True,
            "delta_h": delta_h,
            **station_details,
            "latest_timestamp": latest["timestamp"],
            "previous_timestamp": previous["timestamp"],
        }

    # ---------------------------------------------------------
    # 5. CALCULATE BLOCK-LEVEL STORAGE CHANGE
    # ---------------------------------------------------------

    async def calculate_block_storage(self, state_name="Kerala"):
        if state_name.lower() != "kerala":
            raise ValueError(
                "This calculator currently supports Kerala only."
            )

        # Read observations from the existing cache.
        station_observations = (
            await nwdp_cache.get_station_observations(state_name)
        )

        if not station_observations:
            return []

        # Keep a group for every mapped block represented in the cache,
        # even if all its station pairs are later excluded.
        block_groups = defaultdict(
            lambda: {"included": [], "excluded": []}
        )

        skipped_unmapped = 0

        for station_id, station in station_observations.items():
            mapping = self.station_mapping.get(str(station_id))

            if not mapping or not mapping.get("block_id"):
                skipped_unmapped += 1
                continue

            try:
                specific_yield = float(mapping["specific_yield"])
                block_area_m2 = float(mapping["block_area_m2"])

                if specific_yield <= 0 or block_area_m2 <= 0:
                    raise ValueError("Invalid block properties")

            except (KeyError, TypeError, ValueError):
                logger.warning(
                    "Missing or invalid block properties for station %s",
                    station_id,
                )
                continue

            block_id = str(mapping["block_id"])
            block_entry = {
                "station_id": str(station_id),
                "station_name": station.get("station"),
                "specific_yield": specific_yield,
                "block_area_m2": block_area_m2,
            }

            station_change = self._calculate_station_change(station)

            if not station_change["valid"]:
                block_groups[block_id]["excluded"].append({
                    **block_entry,
                    "reason": station_change["reason"],
                    "previous_observation": station_change.get(
                        "previous_observation"
                    ),
                    "latest_observation": station_change.get(
                        "latest_observation"
                    ),
                    "available_observations": station_change.get(
                        "available_observations", []
                    ),
                    "observation_gap_days": station_change.get(
                        "observation_gap_days"
                    ),
                })
                continue

            block_groups[block_id]["included"].append({
                **block_entry,
                **station_change,
            })

        # -----------------------------------------------------
        # Aggregate valid station changes for each block.
        # -----------------------------------------------------

        results = []

        for block_id, group in block_groups.items():
            all_stations = group["included"] + group["excluded"]
            first_station = all_stations[0]

            specific_yield = first_station["specific_yield"]
            block_area_m2 = first_station["block_area_m2"]

            # Ensure all stations assigned to this block use the
            # same block properties.
            for station in all_stations:
                if (
                    station["specific_yield"] != specific_yield
                    or station["block_area_m2"] != block_area_m2
                ):
                    raise ValueError(
                        f"Inconsistent block properties for {block_id}"
                    )

            included = group["included"]
            excluded = group["excluded"]

            if included:
                mean_delta_h = (
                    sum(item["delta_h"] for item in included)
                    / len(included)
                )

                # Sy is a percentage in the shapefile, so convert it
                # to a fraction only for the calculation.
                change_in_storage_m3 = (
                    mean_delta_h
                    * (specific_yield / 100.0)
                    * block_area_m2
                )

                latest_timestamps = [
                    item["latest_timestamp"] for item in included
                ]
                previous_timestamps = [
                    item["previous_timestamp"] for item in included
                ]

                latest_observation = max(latest_timestamps).isoformat(
                    sep=" "
                )
                oldest_previous_observation = min(
                    previous_timestamps
                ).isoformat(sep=" ")
            else:
                # None means no valid calculation was possible.
                mean_delta_h = None
                change_in_storage_m3 = None
                latest_observation = None
                oldest_previous_observation = None

            results.append({
                "block_id": block_id,
                "block_name": first_station.get("block_name")
                    or self.station_mapping.get(
                        first_station["station_id"], {}
                    ).get("block_name"),
                "district": self.station_mapping.get(
                    first_station["station_id"], {}
                ).get("block_district"),
                "mean_level_change_m": (
                    round(mean_delta_h, 4)
                    if mean_delta_h is not None else None
                ),
                "specific_yield": specific_yield,
                "block_area_m2": round(block_area_m2, 2),
                "change_in_storage_m3": (
                    round(change_in_storage_m3, 2)
                    if change_in_storage_m3 is not None else None
                ),
                # station_count is the number actually used in the
                # calculation, preserving the existing field meaning.
                "station_count": len(included),
                "latest_observation": latest_observation,
                "oldest_previous_observation": (
                    oldest_previous_observation
                ),
            })

        results.sort(key=lambda item: item["block_name"] or "")

        logger.info(
            "Kerala storage calculation completed. "
            "Blocks: %s | Unmapped stations: %s | "
            "Included stations: %s | Excluded stations: %s",
            len(results),
            skipped_unmapped,
            sum(item["station_count"] for item in results),
            sum(len(group["excluded"]) for group in block_groups.values()),
        )

        return results


# Singleton instance
kerala_storage_calculator = KeralaStorageCalculator()