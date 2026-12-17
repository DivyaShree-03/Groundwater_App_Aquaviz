
from collections import defaultdict
from datetime import date, datetime, timedelta
from math import isfinite
from statistics import median, stdev
from typing import Any


# Exact feature order expected by the trained XGBoost model.
FEATURE_COLUMNS = [
    "groundwater_level_m",
    "gw_lag_1d",
    "gw_lag_7d",
    "gw_lag_14d",
    "gw_lag_30d",
    "gw_lag_60d",
    "gw_rolling_mean_7d",
    "gw_rolling_mean_30d",
    "gw_rolling_std_30d",
    "gw_rolling_mean_60d",
    "month",
    "day_of_year",
    "seasonal_sin",
    "seasonal_cos",
]

def aggregate_daily_medians(observations):
    daily_readings = defaultdict(list)

    for item in observations:
        timestamp = datetime.fromisoformat(item["timestamp"])
        observation_date = timestamp.date()

        try:
            gwl = float(item["gwl"])
        except (TypeError, ValueError):
            continue

        if not isfinite(gwl):
            continue

        # AquaViz groundwater-level validation.
        if not (-50 <= gwl <= 1):
            continue

        daily_readings[observation_date].append(gwl)

    return {
        observation_date: median(values)
        for observation_date, values in daily_readings.items()
    }


def build_continuous_daily_calendar(
    daily_data: dict[date, float],
) -> dict[date, float | None]:
    """
    Expand daily observations into a continuous calendar.

    Missing dates remain None.
    No interpolation or forward filling is performed.
    """

    if not daily_data:
        raise ValueError("No valid daily groundwater observations found.")

    first_date = min(daily_data)
    last_date = max(daily_data)

    calendar = {}

    current_date = first_date

    while current_date <= last_date:

        calendar[current_date] = daily_data.get(current_date)

        current_date += timedelta(days=1)

    return calendar


def calculate_mean(
    values: list[float | None],
) -> float | None:
    """
    Calculate the mean of available observations.

    Missing values are ignored.
    Returns None when no valid observations exist.
    """

    valid_values = [
        value for value in values
        if value is not None
    ]

    if not valid_values:
        return None

    return sum(valid_values) / len(valid_values)


def calculate_sample_std(
    values: list[float | None],
) -> float | None:
    """
    Calculate sample standard deviation.

    Uses sample standard deviation (n - 1),
    matching DuckDB STDDEV_SAMP.
    """

    valid_values = [
        value for value in values
        if value is not None
    ]

    if len(valid_values) < 2:
        return None

    return stdev(valid_values)


def generate_features_for_date(
    calendar: dict[date, float | None],
    observation_date: date,
) -> dict[str, Any]:
    """
    Generate the exact 14 training-time features
    for one forecast origin.
    """

    if observation_date not in calendar:
        raise ValueError(
            f"Forecast date {observation_date} is not in the calendar."
        )

    current_level = calendar[observation_date]

    if current_level is None:
        raise ValueError(
            "Groundwater level is missing on the forecast origin."
        )

    def get_lag(days: int) -> float | None:
        lag_date = observation_date - timedelta(days=days)
        return calendar.get(lag_date)

    def get_window(days: int) -> list[float | None]:
        return [
            calendar.get(observation_date - timedelta(days=offset))
            for offset in range(days - 1, -1, -1)
        ]

    # Calendar features.
    month = observation_date.month
    day_of_year = observation_date.timetuple().tm_yday

    angle = 2 * 3.141592653589793 * day_of_year / 365.25

    features = {
        "groundwater_level_m": current_level,

        # Exact calendar-day lags.
        "gw_lag_1d": get_lag(1),
        "gw_lag_7d": get_lag(7),
        "gw_lag_14d": get_lag(14),
        "gw_lag_30d": get_lag(30),
        "gw_lag_60d": get_lag(60),

        # Rolling windows include the current day.
        "gw_rolling_mean_7d": calculate_mean(
            get_window(7)
        ),

        "gw_rolling_mean_30d": calculate_mean(
            get_window(30)
        ),

        "gw_rolling_std_30d": calculate_sample_std(
            get_window(30)
        ),

        "gw_rolling_mean_60d": calculate_mean(
            get_window(60)
        ),

        # Seasonal features.
        "month": month,
        "day_of_year": day_of_year,
        "seasonal_sin": __import__("math").sin(angle),
        "seasonal_cos": __import__("math").cos(angle),
    }

    # Preserve the exact model input order.
    return {
        feature: features[feature]
        for feature in FEATURE_COLUMNS
    }


def build_latest_feature_row(
    history: dict[str, Any],
) -> dict[str, Any]:
    """
    Generate the 14-feature input for the latest valid
    daily groundwater observation.

    Returns:
        forecast_origin
        features
        daily_observations
        calendar_days
    """

    observations = history.get("data", [])

    if not observations:
        raise ValueError("Station history contains no observations.")

    # Step 1: Convert raw readings to daily medians.
    daily_data = aggregate_daily_medians(observations)

    if not daily_data:
        raise ValueError("No valid daily groundwater values available.")

    # Step 2: Create a continuous calendar.
    calendar = build_continuous_daily_calendar(daily_data)

    # Step 3: Use the latest date with a valid groundwater level.
    valid_dates = [
        observation_date
        for observation_date, value in calendar.items()
        if value is not None
    ]

    forecast_origin = max(valid_dates)

    # Step 4: Generate the exact 14 features.
    features = generate_features_for_date(
        calendar=calendar,
        observation_date=forecast_origin,
    )

    return {
        "station_id": history.get("station_id"),
        "station_name": history.get("station_name"),
        "state": history.get("state"),
        "forecast_origin": forecast_origin.isoformat(),
        "daily_observations": len(daily_data),
        "calendar_days": len(calendar),
        "features": features,
    }
