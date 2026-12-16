
import asyncio
import json
from pathlib import Path
from typing import Any
from app.services.nwdp_cache import nwdp_cache

from app.services.nwdp_collector import collect_state_readings
from app.services.nwdp_worker_pool import nwdp_worker_semaphore


METADATA_DIR = (
    Path(__file__).resolve().parents[2]
    / "resolved_nwdp_station_metadata"
)


class NWDPStateRefresher:
    """
    Manages state-wise NWDP groundwater data collection.

    All state collections share the same global worker semaphore.
    """

    async def refresh_state(
        self,
        state_name: str,
    ) -> dict[str, Any]:

        print(f"\nStarting NWDP refresh: {state_name}")

        try:
            result = await collect_state_readings(
                state_name=state_name,
                worker_limit=nwdp_worker_semaphore,
            )

            total = result["total_stations"]
            processed = result["processed_stations"]
            successful = result["successful_readings"]
            failed = len(result["failed_stations"])

            stations_without_readings = (
                result["stations_without_readings"]
            )

            # Check whether any station had resource-level errors.
            resource_errors = sum(
                len(station.get("errors", []))
                for station in result["data"]
            )

            # Classify the overall state refresh.
            if (
                processed == total
                and successful == total
                and failed == 0
                and resource_errors == 0
            ):
                status = "SUCCESS"

            elif successful > 0:
                status = "PARTIAL_SUCCESS"

            else:
                status = "FAILED"

            result["status"] = status
            result["resource_error_count"] = resource_errors

            # Update the shared cache while retaining previous
            # readings for stations that failed or returned no reading.
            if status in ("SUCCESS", "PARTIAL_SUCCESS"):
                await nwdp_cache.update_state(
                    state_name=state_name,
                    new_data=result,
                )

            print(
                f"Completed {state_name}: {status} | "
                f"{successful}/{total} readings"
            )

            return result

        except Exception as exc:

            print(
                f"State refresh failed for {state_name}: {exc}"
            )

            return {
                "state": state_name,
                "status": "FAILED",
                "error": str(exc),
                "total_stations": 0,
                "processed_stations": 0,
                "successful_readings": 0,
                "stations_without_readings": 0,
                "failed_stations": [],
                "data": [],
            }

    async def refresh_all_states(self) -> dict[str, Any]:
        """
        Refresh all 36 state/UT metadata files sequentially.

        Each state's station requests use the shared global
        eight-worker semaphore.
        """

        metadata_files = sorted(
            METADATA_DIR.glob("*.json"),
            key=lambda path: (
                path.stem.lower() != "kerala",
                path.name.lower()
            )
        )

        if not metadata_files:
            raise FileNotFoundError(
                f"No state metadata files found in {METADATA_DIR}"
            )

        state_results = []

        print(
            f"\nStarting NWDP country-wide refresh "
            f"for {len(metadata_files)} states/UTs."
        )

        # Process states sequentially.
        # Station requests within each state can run concurrently.
        for metadata_file in metadata_files:

            try:
                with metadata_file.open(
                    "r",
                    encoding="utf-8",
                ) as file:
                    state_data = json.load(file)

                state_name = state_data.get(
                    "state",
                    metadata_file.stem,
                )

                result = await self.refresh_state(
                    state_name=state_name
                )

                state_results.append(result)

            except Exception as exc:

                state_results.append({
                    "state": metadata_file.stem,
                    "status": "FAILED",
                    "error": str(exc),
                    "total_stations": 0,
                    "processed_stations": 0,
                    "successful_readings": 0,
                    "stations_without_readings": 0,
                    "failed_stations": [],
                    "data": [],
                })

        # Generate country-wide summary.
        successful_states = sum(
            1 for result in state_results
            if result["status"] == "SUCCESS"
        )

        partial_states = sum(
            1 for result in state_results
            if result["status"] == "PARTIAL_SUCCESS"
        )

        failed_states = sum(
            1 for result in state_results
            if result["status"] == "FAILED"
        )

        return {
            "total_states": len(state_results),
            "successful_states": successful_states,
            "partial_states": partial_states,
            "failed_states": failed_states,
            "state_results": state_results,
        }
