
from datetime import datetime
from typing import Any

from pydantic import BaseModel, ConfigDict


class GroundwaterReading(BaseModel):
    model_config = ConfigDict(extra="allow")

    station_id: str
    station_name: str | None = None
    station_type: str | None = None

    latitude: float | None = None
    longitude: float | None = None

    agency: str | None = None
    state_name: str | None = None
    district_name: str | None = None

    acquisition_mode: str | None = None
    station_status: str | None = None

    data_type_code: str | None = None
    description: str | None = None

    water_level: float
    observed_at: datetime
    unit: str | None = None

    major_basin: str | None = None
    tributary: str | None = None
    tehsil: str | None = None
    block: str | None = None
    village: str | None = None

    well_type: str | None = None
    well_depth: float | None = None
    aquifer_type: str | None = None


class GroundwaterFilters(BaseModel):
    state: str
    district: str
    agency: str
    start_date: str
    end_date: str
    page: int
    size: int


class GroundwaterResponse(BaseModel):
    success: bool
    source: str
    dataset: str
    filters: GroundwaterFilters
    count: int
    data: list[GroundwaterReading]
