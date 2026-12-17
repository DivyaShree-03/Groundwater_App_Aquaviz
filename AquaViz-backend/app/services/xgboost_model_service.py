
from pathlib import Path
from typing import Any

import joblib

from app.services.daily_feature_service import FEATURE_COLUMNS


# Backend root directory.
BASE_DIR = Path(__file__).resolve().parents[2]

# Isolated 30-day XGBoost model.
MODEL_PATH = BASE_DIR / "models" / "aquaviz_xgboost_30d.joblib"

# In-memory model bundle.
_model_bundle: dict[str, Any] | None = None


def load_xgboost_model() -> None:
    """
    Load the 30-day XGBoost model once during application startup.
    """

    global _model_bundle

    if not MODEL_PATH.exists():
        raise FileNotFoundError(
            f"XGBoost model file not found: {MODEL_PATH}"
        )

    print("Loading 30-day XGBoost model...")

    bundle = joblib.load(MODEL_PATH)

    required_keys = {
        "model",
        "features",
        "forecast_horizon_days",
        "prediction_unit",
    }

    missing_keys = required_keys - bundle.keys()

    if missing_keys:
        raise ValueError(
            f"Invalid XGBoost bundle. Missing keys: {missing_keys}"
        )

    model = bundle["model"]
    bundle_features = bundle["features"]

    # Verify feature order against our feature-generation service.
    if bundle_features != FEATURE_COLUMNS:
        raise ValueError(
            "XGBoost model features do not match "
            "daily_feature_service.FEATURE_COLUMNS."
        )

    # Verify the estimator's expected feature count.
    if model.n_features_in_ != len(FEATURE_COLUMNS):
        raise ValueError(
            "XGBoost model expects an unexpected number of features."
        )

    _model_bundle = bundle

    print("30-day XGBoost model loaded successfully.")
    print(f"Forecast horizon: {bundle['forecast_horizon_days']} days")
    print(f"Feature count: {len(bundle_features)}")


def get_xgboost_model_bundle() -> dict[str, Any]:
    """
    Return the already-loaded model bundle.
    """

    if _model_bundle is None:
        raise RuntimeError(
            "XGBoost model has not been loaded. "
            "Check the application startup process."
        )

    return _model_bundle
