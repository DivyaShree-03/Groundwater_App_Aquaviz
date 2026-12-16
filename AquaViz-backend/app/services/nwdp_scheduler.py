
import asyncio
import logging

from app.services.nwdp_state_refresher import NWDPStateRefresher


logger = logging.getLogger(__name__)

# Refresh interval: 12 hours
NWDP_REFRESH_INTERVAL = 12 * 60 * 60


class NWDPScheduler:
    """
    Runs country-wide NWDP data refreshes periodically.

    The scheduler:
    - Performs an initial refresh when started.
    - Repeats every 12 hours.
    - Prevents overlapping refresh cycles.
    - Continues running if a refresh cycle encounters an error.
    """

    def __init__(self):
        self.refresher = NWDPStateRefresher()
        self.interval = NWDP_REFRESH_INTERVAL

        self._task = None
        self._refresh_lock = asyncio.Lock()

    async def run_once(self):
        """Manually trigger one country-wide refresh."""

        if self._refresh_lock.locked():
            logger.warning(
                "An NWDP refresh cycle is already running."
            )
            return None

        async with self._refresh_lock:

            logger.info("Starting country-wide NWDP refresh.")

            result = await self.refresher.refresh_all_states()

            logger.info(
                "NWDP refresh completed: "
                "%s successful, %s partial, %s failed states.",
                result["successful_states"],
                result["partial_states"],
                result["failed_states"],
            )

            return result

    async def _run_loop(self):
        """Run the initial refresh and repeat every 12 hours."""

        logger.info("NWDP scheduler started.")

        while True:

            try:
                await self.run_once()

            except asyncio.CancelledError:
                raise

            except Exception:
                logger.exception(
                    "Unexpected error during NWDP refresh cycle."
                )

            logger.info(
                "Next NWDP refresh scheduled in 12 hours."
            )

            await asyncio.sleep(self.interval)

    def start(self):
        """Start the scheduler as a background task."""

        if self._task and not self._task.done():
            logger.warning("NWDP scheduler is already running.")
            return

        self._task = asyncio.create_task(
            self._run_loop(),
            name="nwdp-scheduler",
        )

        logger.info("NWDP scheduler background task created.")

    async def stop(self):
        """Stop the scheduler gracefully."""

        if self._task and not self._task.done():

            self._task.cancel()

            try:
                await self._task

            except asyncio.CancelledError:
                logger.info("NWDP scheduler stopped.")

        self._task = None


# One scheduler instance for the application.
nwdp_scheduler = NWDPScheduler()