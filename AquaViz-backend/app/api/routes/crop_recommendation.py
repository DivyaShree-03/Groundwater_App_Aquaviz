
from fastapi import APIRouter, HTTPException, Query

from crop_guidance import InputError
from app.services.crop_recommendation_service import (
    generate_crop_recommendations,
)

router = APIRouter(
    prefix="/api/v1/crop-guidance",
    tags=["Crop Guidance"],
)


@router.get("/recommendations")
async def get_crop_recommendations(
    state_name: str = Query(..., description="State name"),
    district: str = Query(..., description="District name"),
    month: int = Query(..., ge=1, le=12, description="Month (1-12)"),
):
    """
    Generate district-level crop recommendations using
    the latest groundwater readings available in the NWDP cache.
    """

    try:
        return await generate_crop_recommendations(
            state_name=state_name,
            district=district,
            month=month,
        )

    except FileNotFoundError as exc:
        raise HTTPException(status_code=404, detail=str(exc))

    except InputError as exc:
        raise HTTPException(status_code=422, detail=str(exc))

    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
