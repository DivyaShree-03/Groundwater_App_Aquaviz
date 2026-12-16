
import asyncio
import copy
import time
from collections import OrderedDict
from typing import Any, Callable, Awaitable

from app.services.historical_data_service import get_station_history


# Cache configuration
CACHE_TTL_SECONDS = 60 * 60  # 1 hour
MAX_CACHE_ENTRIES = 100      # Maximum number of station histories


# Each entry: (expiry_time, history_data)
_history_cache: OrderedDict[
    tuple[str, str],
    tuple[float, dict[str, Any]]
] = OrderedDict()

# Tracks ongoing fetches to prevent duplicate NWDP requests
_inflight_tasks: dict[
    tuple[str, str],
    asyncio.Task
] = {}

_cache_lock = asyncio.Lock()


async def _load_and_cache(
    key: tuple[str, str],
    state_name: str,
    station_id: str,
) -> dict[str, Any]:

    history = await get_station_history(
        state_name=state_name,
        station_id=station_id,
    )

    async with _cache_lock:
        expiry_time = time.monotonic() + CACHE_TTL_SECONDS

        _history_cache[key] = (
            expiry_time,
            copy.deepcopy(history),
        )

        _history_cache.move_to_end(key)

        # Remove least recently used entries when limit is reached
        while len(_history_cache) > MAX_CACHE_ENTRIES:
            _history_cache.popitem(last=False)

    return history


async def get_cached_station_history(
    state_name: str,
    station_id: str,
) -> dict[str, Any]:
    """
    Return cached 60-day history if available.
    Otherwise, fetch it from NWDP and cache it.

    Concurrent requests for the same station share one fetch.
    """

    key = (state_name.strip().lower(), str(station_id))

    async with _cache_lock:

        # Check whether a valid cached entry exists
        cached_entry = _history_cache.get(key)

        if cached_entry is not None:
            expiry_time, history = cached_entry

            if time.monotonic() < expiry_time:
                _history_cache.move_to_end(key)
                return copy.deepcopy(history)

            # Expired entry
            del _history_cache[key]

        # Reuse an ongoing fetch for this station
        task = _inflight_tasks.get(key)

        if task is None:
            task = asyncio.create_task(
                _load_and_cache(
                    key=key,
                    state_name=state_name,
                    station_id=station_id,
                )
            )
            _inflight_tasks[key] = task

    try:
        return copy.deepcopy(await task)

    finally:
        async with _cache_lock:
            if _inflight_tasks.get(key) is task and task.done():
                del _inflight_tasks[key]


async def clear_forecast_cache() -> None:
    """Clear cached historical data."""
    async with _cache_lock:
        _history_cache.clear()


async def get_forecast_cache_status() -> dict[str, Any]:
    """Return basic cache statistics."""

    async with _cache_lock:
        return {
            "cached_stations": len(_history_cache),
            "maximum_entries": MAX_CACHE_ENTRIES,
            "cache_ttl_seconds": CACHE_TTL_SECONDS,
            "ongoing_fetches": len(_inflight_tasks),
        }
