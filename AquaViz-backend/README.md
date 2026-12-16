# AquaViz-

## 1. Repository structure

``` text
aquaviz-backend/
├── app/
│   ├── api/
│   │   └── routes/
│   │       └── nwdp.py
│   └── services/
│       ├── kerala_storage_calculator.py
│       ├── nwdp_cache.py
│       ├── nwdp_client.py
│       └── nwdp_collector.py
├── kerala_final_mapping/
│   └── kerala_station_block_mapping.json
├── requirements.txt
└── .gitignore
```

This is a simplified view of the important files; other application
modules and maintained scripts may also be present.

## 2. Prerequisites

Install: - Git - Python 3.13 (recommended to match the development
environment used for this version) - A terminal such as PowerShell,
Command Prompt, or a Linux/macOS terminal - Internet access

Check installations:

``` powershell
git --version
python --version
```

## 3. Get the latest AquaViz backend

### First-time setup

``` powershell
git clone <AQUAVIZ_BACKEND_REPOSITORY_URL>
cd aquaviz-backend
```

Replace `<AQUAVIZ_BACKEND_REPOSITORY_URL>` with the GitHub URL shared by
the project team.

### If you already cloned the repository

Run these commands inside your existing `aquaviz-backend` folder:

``` powershell
git switch main
git pull origin main
```

The latest changes are committed to `main`. Pull before setting up or
running the backend so that you receive the current code and required
Kerala mapping JSON.

## 4. Create and activate a virtual environment

Run from the repository root.

### Windows --- PowerShell

``` powershell
python -m venv .venv
.venv\Scripts\Activate.ps1
```

If PowerShell blocks activation in the current terminal session:

``` powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.venv\Scripts\Activate.ps1
```

### Windows --- Command Prompt

``` cmd
python -m venv .venv
.venv\Scripts\activate.bat
```

### macOS / Linux

``` bash
python3 -m venv .venv
source .venv/bin/activate
```

When activation succeeds, the terminal prompt should show `(.venv)`.

## 5. Install dependencies

With the virtual environment activated:

``` powershell
python -m pip install --upgrade pip
pip install -r requirements.txt
pip check
```

A consistent environment should report:

``` text
No broken requirements found.
```

If installation fails, check that the virtual environment is active and
that the Python version is compatible with the pinned packages in
`requirements.txt`. Share the complete error with the backend team
instead of randomly changing package versions.

## 6. Run the AquaViz backend

From the repository root:

``` powershell
uvicorn app.main:app --reload
```

This command assumes the FastAPI application instance is exposed as
`app` in `app/main.py`. If the application entry point has changed, use
the module path defined by the current application entry point.

Once the server starts, open: - Swagger API documentation:
http://127.0.0.1:8000/docs - ReDoc API documentation:
http://127.0.0.1:8000/redoc

Keep the terminal running while using the API. Stop the server with
`Ctrl + C`.

`--reload` is for local development, not a production deployment
configuration.

## 7. Verify the NWDP API

Use Swagger at http://127.0.0.1:8000/docs to inspect and execute the
routes exposed by the running application.

The current NWDP router includes:

  --------------------------------------------------------------------------------------
  Method                  Endpoint                               Purpose
  ----------------------- -------------------------------------- -----------------------
  GET                     `/api/v1/nwdp/states`                  Retrieves the available
                                                                 state list.

  GET                     `/api/v1/nwdp/stations/{state_name}`   Retrieves station
                                                                 information for the
                                                                 requested state.

  GET                     `/api/v1/nwdp/readings/{state_name}`   Retrieves groundwater
                                                                 readings for the
                                                                 requested state.

  GET                     `/api/v1/nwdp/status`                  Provides NWDP backend
                                                                 status information.
  --------------------------------------------------------------------------------------

Example local requests:

``` text
http://127.0.0.1:8000/api/v1/nwdp/states
http://127.0.0.1:8000/api/v1/nwdp/stations/Kerala
http://127.0.0.1:8000/api/v1/nwdp/readings/Kerala
http://127.0.0.1:8000/api/v1/nwdp/status
```

Use the exact state names and parameters shown in Swagger if a request
returns a validation error.

## 8. Kerala block-level storage-change API

### Retrieve all mapped blocks

``` http
GET /api/v1/nwdp/kerala/storage-change
```

### Filter by district

``` http
GET /api/v1/nwdp/kerala/storage-change?district=ERNAKULAM
```

The district filter is case-insensitive.

The response contains the state, selected district (or `null` when no
district filter is supplied), number of returned blocks, and a `data`
array.

Each block record contains:

  -----------------------------------------------------------------------
  Field                               Description
  ----------------------------------- -----------------------------------
  `block_id`                          Unique block identifier.

  `block_name`                        Block name.

  `district`                          District containing the block.

  `mean_level_change_m`               Mean groundwater-level change from
                                      included station pairs, in metres.

  `specific_yield`                    Specific yield from the mapping
                                      data, expressed as a percentage.

  `block_area_m2`                     Block area in square metres.

  `change_in_storage_m3`              Calculated change in groundwater
                                      storage, in cubic metres.

  `station_count`                     Number of stations included in the
                                      block calculation.

  `latest_observation`                Latest observation timestamp among
                                      included stations.

  `oldest_previous_observation`       Oldest previous-observation
                                      timestamp among included stations.
  -----------------------------------------------------------------------

### Frontend integration

The frontend maintains the Kerala block GeoJSON separately. Join GeoJSON
features to the storage API's `data` records using `block_id`.

A block present in the GeoJSON but absent from the storage response does
**not** mean its storage change is zero. Treat its calculation as
unavailable.

The backend storage endpoint returns accepted/mapped blocks; the
frontend GeoJSON may contain additional polygons without a storage
calculation.

## 9. Important data and runtime notes

-   The current groundwater data source for this backend is NWDP.
-   The latest-reading cache is in memory; it is not a persistent
    database.
-   Do not assume historical readings survive a backend restart.
-   The Kerala storage calculator requires
    `kerala_final_mapping/kerala_station_block_mapping.json`.
-   Do not rename or move the mapping JSON without updating the path in
    `app/services/kerala_storage_calculator.py`.
-   `Kerala_Blocks_Aquifer_SY.zip` and `kerala_blocks.geojson` are
    intentionally excluded from this repository.
-   The frontend GeoJSON is maintained separately; the backend's GeoJSON
    endpoint was removed.
-   The previous India-WRIS rainfall and evapotranspiration ingestion is
    not part of the current NWDP backend.
-   ML recharge estimation and forecasting integration is a separate
    pending development task; do not assume those model APIs are
    available in this version.

## 10. Troubleshooting

### `uvicorn` is not recognized

Check that `.venv` is activated, then run:

``` powershell
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --reload
```

### `ModuleNotFoundError`

Check that the virtual environment is activated and install the
requirements again:

``` powershell
python -m pip install -r requirements.txt
```

### Kerala mapping file not found

Confirm that this file exists relative to the repository root:

``` text
kerala_final_mapping/kerala_station_block_mapping.json
```

If it is missing, pull the latest `main` branch:

``` powershell
git pull origin main
```

Do not substitute the CSV mapping file: the current calculator loads the
JSON file.

### NWDP data is unavailable or no readings appear

Check: 1. The backend is running. 2. The computer has internet access.
3. The `/api/v1/nwdp/status` endpoint for the backend's reported status.
4. The terminal output for NWDP client or collector errors. 5. The state
and station request in Swagger.

NWDP availability and the presence/freshness of observations depend on
the source data. A successful local server startup does not guarantee
that NWDP will return new observations at that moment.

### Port 8000 is already in use

Run on another port:

``` powershell
uvicorn app.main:app --reload --port 8001
```

Then open http://127.0.0.1:8001/docs.

## 11. Update your local backend

Whenever new backend changes are pushed:

``` powershell
git switch main
git pull origin main
```

If dependencies have changed:

``` powershell
pip install -r requirements.txt
```

Restart the server after pulling changes.

## 12. What to include when reporting a setup issue

Share: - Your operating system. - Output of `python --version`. -
Whether `.venv` was activated. - The exact command you ran. - The
complete terminal error. - The endpoint you were trying to access.

Do not share passwords, API credentials, private tokens, or other
secrets in screenshots or messages.

------------------------------------------------------------------------

**AquaViz Backend --- NWDP groundwater data integration and Kerala
block-level storage-change API.**