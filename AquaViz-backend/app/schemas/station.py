
from pydantic import BaseModel


class Station(BaseModel):
    station_id: str
    station_name: str | None = None
    station_type: str | None = None

    latitude: float | None = None
    longitude: float | None = None

    agency: str | None = None
    state_name: str | None = None
    district_name: str | None = None

    station_status: str | None = None
    acquisition_mode: str | None = None

    tehsil: str | None = None
    block: str | None = None
    village: str | None = None

    well_type: str | None = None
    well_depth: float | None = None
    aquifer_type: str | None = None


class StationListResponse(BaseModel):
    success: bool
    source: str
    count: int
    filters: dict[str, str | int]
    data: list[Station]
