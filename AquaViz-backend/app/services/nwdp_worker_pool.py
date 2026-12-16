import asyncio
# Maximum concurrent NWDP station jobs across all states
NWDP_MAX_WORKERS = 8
# One shared semaphore for the entire application
nwdp_worker_semaphore = asyncio.Semaphore(NWDP_MAX_WORKERS)