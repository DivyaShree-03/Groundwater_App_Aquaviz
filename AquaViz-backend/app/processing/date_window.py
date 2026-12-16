from datetime import date, timedelta

def get_recent_date_window(
    lookback_days: int = 200,
    today: date | None = None,
) -> tuple[date, date]:
    """Return the inclusive date window ending on today."""
    if lookback_days < 1:
        raise ValueError("lookback_days must be at least 1.")

    end_date = today or date.today()
    start_date = end_date - timedelta(days=lookback_days - 1)

    return start_date, end_date