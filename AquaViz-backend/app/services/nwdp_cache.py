
import asyncio
from datetime import datetime
from typing import Any


class NWDPCache:

    def __init__(self):
        # Single station cache: latest two observations per station.
        self._station_observation_cache: dict[
            str, dict[str, dict[str, Any]]
        ] = {}

        # Refresh information remains separate from reading data.
        self._state_status: dict[str, dict[str, Any]] = {}

        self._lock = asyncio.Lock()

    def format_station_observations(
        self, station: dict
    ) -> dict | None:
        """
        Convert collector output into the station observation structure.
        """

        metadata = station.get("metadata") or {}
        latest_two = station.get("latest_two_readings") or []

        station_id = station.get("station_id")

        if not station_id or not latest_two:
            return None

        readings = {}

        for item in latest_two[:2]:

            record = item.get("record") or {}
            timestamp = item.get("timestamp")

            if not timestamp:
                continue

            if isinstance(timestamp, datetime):
                timestamp_key = timestamp.strftime(
                    "%Y-%m-%d %H:%M"
                )
            else:
                timestamp_key = str(timestamp)

            gwl = record.get(
                "Groundwater Level Telemetry 6 Hourly (meter)"
            )

            if gwl is None:
                continue

            readings[timestamp_key] = gwl

        if not readings:
            return None

        return {
            "station_id": station_id,
            "station": station.get("station_name"),
            "state": station.get("state"),
            "district": metadata.get("district"),
            "lat": metadata.get("latitude"),
            "long": metadata.get("longitude"),
            "readings": readings,
        }

    def format_latest_reading(self, station: dict) -> dict | None:
        """
        Derive the latest reading using the observation cache structure.

        Preserves the existing frontend's exact 8-field response.
        """

        readings = station.get("readings") or {}

        if not readings:
            return None

        # Timestamp keys use ISO-style YYYY-MM-DD HH:MM format,
        # which can be sorted chronologically as strings.
        latest_timestamp = max(readings.keys())

        return {
            "id": station.get("station_id"),
            "station": station.get("station"),
            "state": station.get("state"),
            "district": station.get("district"),
            "lat": station.get("lat"),
            "long": station.get("long"),
            "gwl": readings[latest_timestamp],
            "timestamp": latest_timestamp,
        }

    def format_latest_two_readings(self, station: dict) -> dict | None:
        """Format a station with its latest and previous cached observations."""

        readings = station.get("readings") or {}

        if not readings:
            return None

        timestamps = sorted(readings.keys(), reverse=True)

        latest_timestamp = timestamps[0]
        previous_timestamp = (
            timestamps[1] if len(timestamps) > 1 else None
        )

        return {
            "id": station.get("station_id"),
            "station": station.get("station"),
            "state": station.get("state"),
            "district": station.get("district"),
            "lat": station.get("lat"),
            "long": station.get("long"),
            "latest": {
                "gwl": readings[latest_timestamp],
                "timestamp": latest_timestamp,
            },
            "previous": (
                {
                    "gwl": readings[previous_timestamp],
                    "timestamp": previous_timestamp,
                }
                if previous_timestamp is not None
                else None
            ),
        }

    async def get_state_with_two_readings(self, state_name: str):
        """Return latest and previous cached observations per station."""

        async with self._lock:

            stations = self._station_observation_cache.get(
                state_name, {}
            )

            result = []

            for station in stations.values():

                formatted = self.format_latest_two_readings(station)

                if formatted is not None:
                    result.append(formatted)

            return result

    async def get_state(self, state_name: str):
        """
        Return the latest reading for every cached station in a state.
        """

        async with self._lock:

            stations = self._station_observation_cache.get(
                state_name, {}
            )

            result = []

            for station in stations.values():

                latest = self.format_latest_reading(station)

                if latest is not None:
                    result.append(latest)

            return result

    async def get_all_states(self):
        """
        Return the latest reading for every station across all states.
        """

        async with self._lock:

            result = {}

            for state, stations in self._station_observation_cache.items():

                result[state] = []

                for station in stations.values():

                    latest = self.format_latest_reading(station)

                    if latest is not None:
                        result[state].append(latest)

            return result

    async def get_station_observations(self, state_name: str):
        """
        Return both observations for every station in a state.
        """

        async with self._lock:

            stations = self._station_observation_cache.get(
                state_name, {}
            )

            return {
                station_id: {
                    **station,
                    "readings": station["readings"].copy(),
                }
                for station_id, station in stations.items()
            }

    async def get_all_station_observations(self):
        """
        Return both observations for all cached stations.
        """

        async with self._lock:

            return {
                state: {
                    station_id: {
                        **station,
                        "readings": station["readings"].copy(),
                    }
                    for station_id, station in stations.items()
                }
                for state, stations
                in self._station_observation_cache.items()
            }

    async def update_state(self, state_name: str, new_data: dict):
        """
        Update the station observation cache.

        Previous successful observations are preserved when a station
        has no valid observations in the current refresh.
        """

        async with self._lock:

            previous_stations = self._station_observation_cache.get(
                state_name, {}
            )

            merged_stations = previous_stations.copy()

            successful_count = 0

            for station in new_data.get("data", []):

                station_id = station.get("station_id")

                if not station_id:
                    continue

                formatted = self.format_station_observations(station)

                if formatted is None:
                    continue

                merged_stations[station_id] = formatted
                successful_count += 1

            self._station_observation_cache[state_name] = (
                merged_stations
            )

            self._state_status[state_name] = {
                "status": new_data.get("status"),
                "total_stations": new_data.get(
                    "total_stations", 0
                ),
                "successful_readings_this_refresh": successful_count,
                "cached_station_count": len(merged_stations),
                "cache_updated_at": datetime.now().isoformat(),
            }

            return [
                self.format_latest_reading(station)
                for station in merged_stations.values()
                if station.get("readings")
            ]

    async def get_cache_status(self):
        async with self._lock:
            return self._state_status.copy()


nwdp_cache = NWDPCache()
