
import json
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd

from app.services.forecast_cache import get_cached_station_history
from app.services.nwdp_collector import (
    METADATA_DIR,
    normalize_state_filename,
)
from app.services.persistence_forecaster import forecast_7_day
from app.services.daily_feature_service import (
    build_latest_feature_row,
    aggregate_daily_medians,
)
from app.services.xgboost_model_service import get_xgboost_model_bundle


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

    # Retrieve shared historical data.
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



async def generate_30_day_forecast(
    state_name: str,
    district: str,
    station_name: str,
) -> dict[str, Any]:
    """
    Generate a 30-day groundwater forecast using XGBoost
    and return the previous 30 calendar days of actual data.
    """

    # 1. Resolve station metadata.
    station = resolve_station(
        state_name=state_name,
        district=district,
        station_name=station_name,
    )

    station_id = station["station_id"]

    # 2. Retrieve shared historical data.
    history = await get_cached_station_history(
        state_name=state_name,
        station_id=station_id,
    )

    observations = history.get("data", [])

    if not observations:
        raise ValueError(
            "No groundwater observations are available for this station."
        )

    # 3. Generate the 14 features.
    feature_result = build_latest_feature_row(history)
    feature_values = feature_result["features"]

    # 4. Retrieve the loaded XGBoost model.
    bundle = get_xgboost_model_bundle()
    model = bundle["model"]
    feature_columns = bundle["features"]

    # 5. Prepare model input in training feature order.
    input_values = []

    for feature_name in feature_columns:
        value = feature_values.get(feature_name)

        if value is None:
            input_values.append(np.nan)
        else:
            numeric_value = float(value)

            if not np.isfinite(numeric_value):
                input_values.append(np.nan)
            else:
                input_values.append(numeric_value)

    model_input = pd.DataFrame(
        [input_values],
        columns=feature_columns,
    )

    # 6. Generate the 30-day prediction.
    prediction = float(model.predict(model_input)[0])

    if not np.isfinite(prediction):
        raise ValueError(
            "The XGBoost model returned an invalid prediction."
        )

    # 7. Identify forecast origin.
    forecast_origin = datetime.fromisoformat(
        feature_result["forecast_origin"]
    )

    # Previous 30 calendar days, including forecast origin.
    actual_start_date = (
        forecast_origin.date() - timedelta(days=29)
    )

    actual_end_date = forecast_origin.date()

    # 8. Keep only valid observations in the actual-data window.
    valid_observations = []

    for item in observations:
        try:
            timestamp = parse_timestamp(item["timestamp"])
            gwl = float(item["gwl"])

            if not np.isfinite(gwl):
                continue

            if not (-50 <= gwl <= 1):
                continue

            if not (
                actual_start_date
                <= timestamp.date()
                <= actual_end_date
            ):
                continue

            valid_observations.append({
                "timestamp": timestamp.isoformat(),
                "gwl": gwl,
            })

        except (ValueError, TypeError, KeyError):
            continue

    # 9. Calculate daily medians.
    daily_medians = aggregate_daily_medians(
        valid_observations
    )

    daily_reading_counts = {}

    for item in valid_observations:
        observation_date = datetime.fromisoformat(
            item["timestamp"]
        ).date()

        daily_reading_counts[observation_date] = (
            daily_reading_counts.get(observation_date, 0) + 1
        )

    actual_data = []

    for observation_date, daily_median in sorted(
        daily_medians.items()
    ):
        actual_data.append({
            "date": observation_date.isoformat(),
            "gwl": round(daily_median, 3),
            "readings_count": daily_reading_counts[observation_date],
        })

    # 10. Forecast date.
    forecast_timestamp = (
        forecast_origin + timedelta(days=30)
    )

    # 11. Return combined response.
    return {
        "station_id": station_id,
        "station_name": history["station_name"],
        "district": district,
        "state": state_name,
        "forecast_type": "30_day",
        "actual_data": actual_data,
        "latest_observation": {
            "date": actual_end_date.isoformat(),
            "groundwater_level_m": feature_values[
                "groundwater_level_m"
            ],
        },
        "forecast": {
            "forecast_horizon_days": 30,
            "predicted_groundwater_level_m": prediction,
            "forecast_timestamp": forecast_timestamp.date().isoformat(),
            "method": "xgboost",
            "unit": bundle["prediction_unit"],
        },
        "feature_metadata": {
            "feature_count": len(feature_columns),
            "daily_observations": feature_result["daily_observations"],
            "calendar_days": feature_result["calendar_days"],
        },
    }
