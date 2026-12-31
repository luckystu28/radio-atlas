# Range Model Phase 2 Plan — FCC ASR Tower Snapping

> **Status:** Plan only (not yet implemented). Note that the **USGS 3DEP terrain HAAT** half of the original Phase 2 scope has already been implemented on `feature/repeater-range-model` (`tools/catalog/usgs_haat.py`, wired into `build_catalog.py` and `refresh-catalog.yml`).

## Goal

Improve antenna height above ground level (AGL) for amateur repeaters and FCC rows that lack a licensed HAAT by snapping sites to nearby registered towers in the **FCC Antenna Structure Registration (ASR)** weekly public bulk dataset, replacing the fixed 30 m default AGL with actual registered tower height before computing USGS 3DEP terrain HAAT.

## Data Source: FCC Antenna Structure Registration (ASR)

- **Endpoint:** `https://data.fcc.gov/download/pub/uls/complete/r_tower.zip` (FCC ULS weekly complete ASR registration archive; note: automated HEAD checks receive HTTP 403 without browser/standard curl headers, so size below is an estimate based on FCC ULS archive norms).
- **License / Terms:** US federal government public-domain data (17 U.S.C. § 105).
- **Estimated Records:** ~198,000 registered antenna structures nationwide (towers > 200 ft AGL or near airports).
- **Key Tables inside `r_tower.zip`:**
  - `CO.dat` — Coordinates (DMS lat/lon, datum) keyed by `unique_system_identifier` / `registration_number`.
  - `RA.dat` — Registration header (status `Constructed` vs `Cancelled`/`Terminated`, overall structure height above ground in meters `overall_height_agl`, ground elevation).
- **Estimated Download & Cache Size:**
  - Compressed `r_tower.zip`: **~45–60 MB** (estimate; weekly snapshot).
  - Extracted active-tower spatial index (only `Constructed` towers with lat, lon, and `overall_height_agl`, packed as a compact parquet/pickle/JSON for CI): **~6–8 MB**.
  - **Bundled app size impact:** **0 bytes** of tower data bundled in the APK. Only the resulting refined integer `haat_meters` (and optional `ASR + USGS 3DEP HAAT` note tag) is written into the existing state `.bin` catalog files (~0–20 KB delta across all 51 states).

## Matching & Computation Algorithm (Catalog Build Time)

1. **Extract active ASR towers** in `tools/catalog/asr_extract.py`:
   - Filter `RA.dat` to status `C` (Constructed) with finite `overall_height_agl` in `[10, 650]` m.
   - Join with `CO.dat` for WGS84/NAD83 lat/lon.
   - Build a 2D spatial KD-tree (via `scipy.spatial.cKDTree` or `shapely.STRtree`, already in `requirements.txt`) in local metric projection or degree-scaled coordinates.
2. **Snap repeaters & missing-HAAT sites** prior to `usgs_haat.py`:
   - For each HearHam repeater or FCC site without licensed HAAT, query the nearest constructed ASR tower within a conservative **snap radius of 150 m** (optional 250 m fallback only if a single unambiguous tower exists within 500 m).
   - **Mounted antenna AGL heuristic:** Amateur/LMR antennas are rarely at the very lightning-rod tip of a commercial tower; use `min(0.85 * overall_height_agl, overall_height_agl - 5 m)` (floored at 30 m) as the estimated antenna AGL.
   - Do **not** overwrite a repeater's coordinates (only adopt the estimated AGL for HAAT computation), or if snapping coordinates is desired later, gate it on distance <= 100 m.
3. **Compute HAAT with USGS 3DEP:**
   - Pass the tower-derived AGL into `usgs_haat.compute_haat_from_sampler(lat, lon, agl_m, store.sample)`.
   - Tag the row `notes` with `USGS 3DEP + FCC ASR HAAT` so the Detail sheet can explain that both tower height and terrain were estimated.

## Offline Storage & CI Handling

- **Completely offline on-device:** All ASR parsing, KD-tree snapping, and USGS 3DEP HAAT calculation happen in `tools/catalog/build_catalog.py` during weekly `refresh-catalog.yml` CI runs. The mobile app makes zero network calls and bundles zero tower databases.
- **CI runtime impact:** Downloading `r_tower.zip` (~50 MB) + extracting ~198k rows + `STRtree` nearest-neighbor lookup for ~64k unique sites adds an estimated **~15–25 seconds** to the weekly GitHub Actions catalog refresh.
- **Fallback:** If `r_tower.zip` is unavailable or a site has no ASR tower within 150 m (common for rooftop, water-tank, and unregistered < 200 ft hilltop repeaters), fall back seamlessly to the existing 30 m / 10 m / 20 m AGL defaults.

## Complexity & Risk Assessment

- **Implementation complexity:** **Low–Medium (~150–200 LOC Python + unit tests)** — reuses the existing `tools/catalog/uls_extract.py` pipe-delimited FCC parser pattern and `shapely.STRtree` already used by `Counties`.
- **Main accuracy caveats:**
  - HearHam coordinates are frequently rounded to city/ZIP centroids or 2–3 decimal places (~1 km uncertainty), so a tight 150 m snap radius avoids false matches to unrelated cell towers while only catching accurately geocoded repeaters.
  - Multiple towers on a shared hilltop farm (common in Appalachia and western mountains) may have different heights; picking the nearest tower within 150 m is reasonable, or taking the median height of towers within 150 m avoids outliers.
  - Should be validated against a ground-truth sample of 20–30 repeaters with known published tower heights before enabling in production.
