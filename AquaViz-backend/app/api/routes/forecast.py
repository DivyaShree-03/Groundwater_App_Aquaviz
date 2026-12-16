
from fastapi import APIRouter, HTTPException, Query

from app.services.forecast_service import generate_7_day_forecast


router = APIRouter(
    prefix="/api/v1/forecast",
    tags=["Groundwater Forecast"],
)


# --------------------------------------------------
# 1. SEVEN-DAY GROUNDWATER FORECAST API
# --------------------------------------------------

@router.get("/stations/7-day")
async def get_7_day_forecast(
    state_name: str = Query(
        ...,
        description="Selected state.",
    ),
    district: str = Query(
        ...,
        description="Selected district.",
    ),
    station_name: str = Query(
        ...,
        description="Selected station name.",
    ),
):
    """
    Return daily actual groundwater values
    and a day-7 persistence forecast.
    """

    try:
        result = await generate_7_day_forecast(
            state_name=state_name,
            district=district,
            station_name=station_name,
        )

        return {
            "source": "NWDP",
            **result,
        }

    except FileNotFoundError as exc:
        raise HTTPException(
            status_code=404,
            detail=str(exc),
        )

    except ValueError as exc:
        raise HTTPException(
            status_code=422,
            detail=str(exc),
        )

    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail=f"Unable to generate forecast: {str(exc)}",
        )
