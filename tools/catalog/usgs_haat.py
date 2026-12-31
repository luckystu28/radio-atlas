#!/usr/bin/env python3
"""USGS 3DEP terrain-based HAAT computation for Radio Atlas catalog builds.

Computes Height Above Average Terrain (HAAT) using the standard FCC/ITU 8-radial
method (0, 45, 90, 135, 180, 225, 270, 315 deg; 3 to 16 km at 1 km intervals):
    HAAT = (site_ground_elevation_m + antenna_agl_m) - mean(radial_elevations_m)

Data source: USGS 3D Elevation Program (3DEP) 1-arc-second Cloud-Optimized
GeoTIFFs (public domain), hosted on AWS S3 via the USGS National Map:
    https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/1/TIFF/current/{tile}/USGS_1_{tile}.tif

To keep download bandwidth and CI cache size practical across the entire US
(~1,224 1x1 deg tiles), this module fetches only the built-in COG overview
closest to ~450x450 px (IFD 3, ~8 arc-second / ~240 m posting, ~600-800 KB per
tile via HTTP Range requests vs ~50 MB for the full 1-arc-second tile) and
caches each tile locally as a zlib-compressed int16 grid (~150 KB/tile).
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import math
import struct
import sys
import time
import urllib.error
import urllib.request
import zlib
from pathlib import Path
from typing import Callable, Optional

import numpy as np

# Documented default antenna heights above ground level (AGL) when unknown.
DEFAULT_REPEATER_AGL_M = 30.0  # ~100 ft typical amateur/commercial repeater tower
DEFAULT_NODE_AGL_M = 10.0  # ~33 ft typical simplex personal/club node mast
DEFAULT_FCC_BASE_AGL_M = 20.0  # ~65 ft typical base/fixed antenna mast

HAAT_TAG = "USGS 3DEP HAAT"
NODATA_INT16 = -32768
EARTH_RADIUS_KM = 6371.0

# 8 standard FCC/ITU radials, sampled every 1 km from 3 km to 16 km (112 samples).
RADIAL_AZIMUTHS_DEG = tuple(range(0, 360, 45))
RADIAL_DISTANCES_KM = tuple(range(3, 17))


def tile_name_for(lat: float, lon: float) -> str:
    """Return USGS 3DEP 1x1 deg tile name (NW corner) for (lat, lon)."""
    n = math.ceil(lat)
    w = -math.floor(lon)
    ns = "n" if n >= 0 else "s"
    ew = "w" if w >= 0 else "e"
    return f"{ns}{abs(n):02d}{ew}{abs(w):03d}"


def parse_tile_nw(tile: str) -> tuple[int, int]:
    """Return (north_lat_deg, west_lon_deg_signed) for a tile name like 'n40w077'."""
    ns = 1 if tile[0] == "n" else -1
    lat_n = ns * int(tile[1:3])
    ew = -1 if tile[3] == "w" else 1
    lon_w = ew * int(tile[4:7])
    return lat_n, lon_w


def radial_points(lat: float, lon: float) -> list[tuple[float, float]]:
    """Return (lat, lon) sample points along 8 radials from 3 to 16 km."""
    lat1 = math.radians(lat)
    lon1 = math.radians(lon)
    sin_lat1 = math.sin(lat1)
    cos_lat1 = math.cos(lat1)
    pts: list[tuple[float, float]] = []
    for az_deg in RADIAL_AZIMUTHS_DEG:
        az = math.radians(az_deg)
        sin_az = math.sin(az)
        cos_az = math.cos(az)
        for d_km in RADIAL_DISTANCES_KM:
            ang = d_km / EARTH_RADIUS_KM
            sin_ang = math.sin(ang)
            cos_ang = math.cos(ang)
            lat2 = math.asin(sin_lat1 * cos_ang + cos_lat1 * sin_ang * cos_az)
            lon2 = lon1 + math.atan2(
                sin_az * sin_ang * cos_lat1,
                cos_ang - sin_lat1 * math.sin(lat2),
            )
            pts.append((math.degrees(lat2), math.degrees(lon2)))
    return pts


def compute_site_terrain_stats(
    lat: float,
    lon: float,
    sample_fn: Callable[[float, float], Optional[float]],
) -> Optional[tuple[float, float]]:
    """Compute (site_elevation_m, average_terrain_3_16km_m) using sample_fn.

    Returns None if site ground elevation cannot be sampled or fewer than half
    of the radial points have valid elevation.
    """
    site_elev = sample_fn(lat, lon)
    if site_elev is None:
        return None
    vals: list[float] = []
    for rlat, rlon in radial_points(lat, lon):
        v = sample_fn(rlat, rlon)
        if v is not None:
            vals.append(v)
    if len(vals) < 32:
        return None
    aat = sum(vals) / len(vals)
    return site_elev, aat


def compute_haat_from_sampler(
    lat: float,
    lon: float,
    agl_m: float,
    sample_fn: Callable[[float, float], Optional[float]],
) -> Optional[float]:
    """Compute HAAT in meters: (site_elev + agl_m) - AAT(3..16 km)."""
    stats = compute_site_terrain_stats(lat, lon, sample_fn)
    if stats is None:
        return None
    site_elev, aat = stats
    return (site_elev + agl_m) - aat


def _http_range(url: str, start: int, end: int, timeout: float = 25.0) -> bytes:
    req = urllib.request.Request(
        url,
        headers={
            "Range": f"bytes={start}-{end}",
            "User-Agent": "RadioAtlasCatalogBuilder/1.0 (+https://github.com/luckystu28/radio-atlas)",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def _parse_ifds(hdr: bytes) -> list[dict[int, tuple[int, int, int]]]:
    if len(hdr) < 8:
        return []
    endian = "<" if hdr[:2] == b"II" else ">"
    magic = struct.unpack(endian + "H", hdr[2:4])[0]
    if magic != 42:
        return []
    ifd_off = struct.unpack(endian + "I", hdr[4:8])[0]
    ifds: list[dict[int, tuple[int, int, int]]] = []
    while ifd_off and ifd_off + 2 < len(hdr):
        n = struct.unpack(endian + "H", hdr[ifd_off : ifd_off + 2])[0]
        if ifd_off + 2 + n * 12 + 4 > len(hdr):
            break
        tags: dict[int, tuple[int, int, int]] = {}
        for i in range(n):
            o = ifd_off + 2 + i * 12
            tag, typ, cnt, val = struct.unpack(endian + "HHII", hdr[o : o + 12])
            if typ == 3 and cnt == 1:
                val = struct.unpack(endian + "H", hdr[o + 8 : o + 10])[0]
            tags[tag] = (typ, cnt, val)
        ifds.append(tags)
        ifd_off = struct.unpack(endian + "I", hdr[ifd_off + 2 + n * 12 : ifd_off + 6 + n * 12])[0]
    return ifds


def fetch_usgs_overview_grid(tile: str) -> Optional[np.ndarray]:
    """Fetch the compact ~450x450 overview grid (int16 meters) for a USGS 3DEP tile."""
    import imagecodecs  # Lazy import so synthetic unit tests work without imagecodecs

    urls = [
        f"https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/1/TIFF/current/{tile}/USGS_1_{tile}.tif",
        f"https://prd-tnm.s3.amazonaws.com/StagedProducts/Elevation/2/TIFF/current/{tile}/USGS_2_{tile}.tif",
    ]
    for url in urls:
        try:
            hdr = _http_range(url, 0, 32767)
        except urllib.error.HTTPError as e:
            if e.code in (403, 404):
                continue
            raise
        except Exception:
            continue

        endian = "<" if hdr[:2] == b"II" else ">"
        ifds = _parse_ifds(hdr)
        if not ifds:
            continue

        # Pick the smallest overview with width >= 350 (typically IFD 3: 451x451, 1 tile)
        chosen = None
        for tags in reversed(ifds):
            w = tags.get(256, (0, 0, 0))[2]
            if w >= 350 and 324 in tags and 325 in tags:
                chosen = tags
                break
        if chosen is None:
            chosen = ifds[-1]

        w, h = chosen[256][2], chosen[257][2]
        tw, th = chosen[322][2], chosen[323][2]
        comp = chosen.get(259, (0, 0, 1))[2]
        pred = chosen.get(317, (0, 0, 1))[2]
        offs_tag, cnts_tag = chosen[324], chosen[325]

        if offs_tag[1] == 1:
            offs, cnts = [offs_tag[2]], [cnts_tag[2]]
        else:
            if offs_tag[2] + offs_tag[1] * 4 > len(hdr) or cnts_tag[2] + cnts_tag[1] * 4 > len(hdr):
                continue
            offs = list(struct.unpack(f"{endian}{offs_tag[1]}I", hdr[offs_tag[2] : offs_tag[2] + offs_tag[1] * 4]))
            cnts = list(struct.unpack(f"{endian}{cnts_tag[1]}I", hdr[cnts_tag[2] : cnts_tag[2] + cnts_tag[1] * 4]))

        min_off = min(offs)
        max_end = max(o + c for o, c in zip(offs, cnts))
        data = _http_range(url, min_off, max_end - 1)

        nx = (w + tw - 1) // tw
        ny = (h + th - 1) // th
        grid = np.full((ny * th, nx * tw), np.nan, dtype=np.float32)

        for ti, (off, cnt) in enumerate(zip(offs, cnts)):
            chunk = data[off - min_off : off - min_off + cnt]
            if comp == 5:
                raw = imagecodecs.lzw_decode(chunk)
            elif comp == 8:
                raw = zlib.decompress(chunk)
            elif comp == 1:
                raw = chunk
            else:
                raise RuntimeError(f"Unsupported TIFF compression {comp} in {tile}")
            arr = np.frombuffer(raw, dtype=endian + "f4").reshape(th, tw).copy()
            if pred == 3:
                arr = imagecodecs.floatpred_decode(arr, axis=-1)
            ty, tx = divmod(ti, nx)
            grid[ty * th : (ty + 1) * th, tx * tw : (tx + 1) * tw] = arr

        cropped = grid[:h, :w]
        valid = np.isfinite(cropped) & (cropped > -500.0) & (cropped < 9000.0)
        out = np.full((h, w), NODATA_INT16, dtype=np.int16)
        out[valid] = np.rint(cropped[valid]).astype(np.int16)
        return out

    return None


class UsgsElevationStore:
    """Disk-cached USGS 3DEP overview elevation store (.z16 files)."""

    def __init__(self, cache_dir: Path):
        self.cache_dir = Path(cache_dir)
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self._mem: dict[str, Optional[np.ndarray]] = {}

    def _tile_path(self, tile: str) -> Path:
        return self.cache_dir / f"{tile}.z16"

    def _miss_path(self, tile: str) -> Path:
        return self.cache_dir / f"{tile}.miss"

    def load_or_fetch(self, tile: str) -> Optional[np.ndarray]:
        if tile in self._mem:
            return self._mem[tile]
        p = self._tile_path(tile)
        if p.exists():
            raw = zlib.decompress(p.read_bytes())
            h, w = struct.unpack("<HH", raw[:4])
            arr = np.frombuffer(raw[4:], dtype="<i2").reshape(h, w)
            self._mem[tile] = arr
            return arr
        if self._miss_path(tile).exists():
            self._mem[tile] = None
            return None

        arr = fetch_usgs_overview_grid(tile)
        if arr is None:
            self._miss_path(tile).write_text("404\n")
            self._mem[tile] = None
            return None
        h, w = arr.shape
        payload = struct.pack("<HH", h, w) + arr.astype("<i2").tobytes()
        p.write_bytes(zlib.compress(payload, 6))
        self._mem[tile] = arr
        return arr

    def prefetch_tiles(self, tiles: set[str], workers: int = 16) -> tuple[int, int, int]:
        """Download any uncached tiles concurrently. Returns (cached, fetched, missing)."""
        todo = [t for t in sorted(tiles) if not self._tile_path(t).exists() and not self._miss_path(t).exists()]
        cached = len(tiles) - len(todo)
        fetched = 0
        missing = 0
        if todo:
            with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
                futs = {ex.submit(self.load_or_fetch, t): t for t in todo}
                done = 0
                for fut in concurrent.futures.as_completed(futs):
                    done += 1
                    try:
                        res = fut.result()
                        if res is not None:
                            fetched += 1
                        else:
                            missing += 1
                    except Exception as e:
                        missing += 1
                        print(f"  [warn] tile {futs[fut]} failed: {e}", file=sys.stderr)
                    if done % 100 == 0 or done == len(todo):
                        print(f"  3DEP tiles: {done}/{len(todo)} fetched ({fetched} ok, {missing} miss)", flush=True)
        return cached, fetched, missing

    def sample(self, lat: float, lon: float) -> Optional[float]:
        tile = tile_name_for(lat, lon)
        grid = self._mem.get(tile)
        if tile not in self._mem:
            grid = self.load_or_fetch(tile)
        if grid is None:
            return None
        lat_n, lon_w = parse_tile_nw(tile)
        h, w = grid.shape
        # USGS 1-arc-second tiles include a 6-arc-second overlap margin on each edge.
        margin = 6.0 / 3600.0
        lat_top = lat_n + margin
        lat_bot = (lat_n - 1) - margin
        lon_left = lon_w - margin
        lon_right = (lon_w + 1) + margin
        r = int(round((lat_top - lat) / (lat_top - lat_bot) * (h - 1)))
        c = int(round((lon - lon_left) / (lon_right - lon_left) * (w - 1)))
        r = max(0, min(h - 1, r))
        c = max(0, min(w - 1, c))
        v = int(grid[r, c])
        if v == NODATA_INT16:
            return None
        return float(v)


def _needs_haat(r: tuple, sources: list[str]) -> Optional[float]:
    """Return default AGL meters if row needs USGS HAAT, else None."""
    # row tuple layout from build_catalog.py:
    # (fips, svc_idx, name, call, src_idx, city, lat, lon, hz, mode, erp, haat, inp, tone, notes)
    lat, lon, hz, haat, inp, notes = r[6], r[7], r[8], r[11], r[12], r[14]
    if lat is None or lon is None or hz < 30_000_000:
        return None
    src = sources[r[4]]
    if src == "HearHam":
        is_simplex = inp is None or abs(inp - hz) <= 1
        return DEFAULT_NODE_AGL_M if is_simplex else DEFAULT_REPEATER_AGL_M
    if src.startswith("FCC") and haat is None:
        is_rep = (inp is not None and abs(inp - hz) > 1) or "repeater" in (notes or "").lower()
        return DEFAULT_REPEATER_AGL_M if is_rep else DEFAULT_FCC_BASE_AGL_M
    return None


def _tiles_for_sites(sites: set[tuple[float, float]]) -> set[str]:
    tiles: set[str] = set()
    for lat, lon in sites:
        for dlat in (-0.16, 0.0, 0.16):
            for dlon in (-0.22, 0.0, 0.22):
                la = lat + dlat
                lo = lon + dlon
                if 17.0 <= la <= 72.5 and -180.0 <= lo <= -64.0:
                    tiles.add(tile_name_for(la, lo))
    return tiles


def enrich_rows_with_usgs_haat(
    rows: list[tuple],
    sources: list[str],
    cache_dir: Path,
    workers: int = 16,
) -> tuple[list[tuple], dict]:
    """Compute USGS 3DEP terrain HAAT for HearHam & FCC missing-HAAT rows."""
    t0 = time.time()
    needed_indices: list[tuple[int, float]] = []
    unique_sites: set[tuple[float, float]] = set()
    for idx, r in enumerate(rows):
        agl = _needs_haat(r, sources)
        if agl is not None:
            needed_indices.append((idx, agl))
            unique_sites.add((round(r[6], 4), round(r[7], 4)))

    if not unique_sites:
        return rows, {"sites": 0, "updated_rows": 0, "tiles": 0, "elapsed_s": 0.0}

    tiles = _tiles_for_sites(unique_sites)
    print(f"USGS 3DEP HAAT: {len(needed_indices)} rows, {len(unique_sites)} unique sites, {len(tiles)} tiles", flush=True)
    store = UsgsElevationStore(cache_dir)
    cached, fetched, missing = store.prefetch_tiles(tiles, workers=workers)

    # Pre-load all available tiles into memory for fast radial sampling
    for t in tiles:
        if t not in store._mem:
            store.load_or_fetch(t)

    site_stats: dict[tuple[float, float], tuple[float, float]] = {}
    for lat, lon in unique_sites:
        st = compute_site_terrain_stats(lat, lon, store.sample)
        if st is not None:
            site_stats[(lat, lon)] = st

    out = list(rows)
    updated = 0
    for idx, agl in needed_indices:
        r = out[idx]
        key = (round(r[6], 4), round(r[7], 4))
        st = site_stats.get(key)
        if st is None:
            continue
        site_elev, aat = st
        haat = int(round((site_elev + agl) - aat))
        notes = r[14] or ""
        if HAAT_TAG not in notes:
            notes = f"{notes} · {HAAT_TAG}" if notes else HAAT_TAG
        out[idx] = r[:11] + (haat,) + r[12:14] + (notes,)
        updated += 1

    elapsed = round(time.time() - t0, 1)
    summary = {
        "sites": len(unique_sites),
        "sites_computed": len(site_stats),
        "updated_rows": updated,
        "tiles_total": len(tiles),
        "tiles_cached": cached,
        "tiles_fetched": fetched,
        "tiles_missing": missing,
        "elapsed_s": elapsed,
    }
    print(f"USGS 3DEP HAAT done in {elapsed}s: {json.dumps(summary)}", flush=True)
    return out, summary


# --- Bundled .bin decoder for in-place catalog enrichment ----------------------------------------
def _read_varints(buf: bytes) -> list[int]:
    out = []
    i = 0
    n = len(buf)
    while i < n:
        v = 0
        shift = 0
        while True:
            b = buf[i]
            i += 1
            v |= (b & 127) << shift
            if b < 128:
                break
            shift += 7
        out.append(v)
    return out


def _unzig(v: int) -> int:
    return (v >> 1) if (v & 1) == 0 else -((v + 1) >> 1)


def decode_state_bin(packed: bytes, fips_order: list[str]) -> list[tuple]:
    """Decode one state .bin file back into build_catalog.row tuples."""
    raw = zlib.decompress(packed)
    heads_n, kids_n = struct.unpack("<II", raw[:8])
    pos = 8
    blocks: list[bytes] = []
    while pos < len(raw):
        blen = struct.unpack("<I", raw[pos : pos + 4])[0]
        pos += 4
        blocks.append(raw[pos : pos + blen])
        pos += blen

    bi = 0
    def next_ints():
        nonlocal bi
        v = _read_varints(blocks[bi]); bi += 1; return v
    def next_strings():
        nonlocal bi
        table = blocks[bi].decode("utf-8").split("\n") if blocks[bi] else [""]
        bi += 1
        idxs = _read_varints(blocks[bi]); bi += 1
        return [table[k] for k in idxs]
    def next_lines():
        nonlocal bi
        v = blocks[bi].decode("utf-8").split("\n") if blocks[bi] else [""] * heads_n
        bi += 1
        return v

    counts = next_ints()
    fips_idx = next_ints()
    svc_idx = next_ints()
    src_idx = next_ints()
    names = next_strings()
    calls = next_lines()
    cities = next_strings()
    lat_enc = next_ints()
    lon_enc = next_ints()

    lats: list[Optional[float]] = []
    prev = 0
    for v in lat_enc:
        if v == 0:
            lats.append(None)
        else:
            prev += _unzig(v - 1)
            lats.append(round(prev / 1e4, 4))
    lons: list[Optional[float]] = []
    prev = 0
    for v in lon_enc:
        if v == 0:
            lons.append(None)
        else:
            prev += _unzig(v - 1)
            lons.append(round(prev / 1e4, 4))

    freq_deltas = next_ints()
    freqs = []
    acc = 0
    for d in freq_deltas:
        acc += d
        freqs.append(acc)

    kid_freq_deltas = next_ints()
    modes = next_strings()
    erp_strs = next_strings()
    haat_enc = next_ints()
    inp_enc = next_ints()
    tones = next_strings()
    notes = next_strings()

    rows: list[tuple] = []
    ki = 0
    for hi in range(heads_n):
        f_prev = 0
        for _ in range(counts[hi]):
            f_prev += _unzig(kid_freq_deltas[ki])
            hz = freqs[f_prev]
            erp = None if not erp_strs[ki] else float(erp_strs[ki])
            haat = None if haat_enc[ki] == 0 else _unzig(haat_enc[ki] - 1)
            inp = None if inp_enc[ki] == 0 else freqs[inp_enc[ki] - 1]
            rows.append((
                fips_order[fips_idx[hi]],
                svc_idx[hi],
                names[hi],
                calls[hi],
                src_idx[hi],
                cities[hi],
                lats[hi],
                lons[hi],
                hz,
                modes[ki],
                erp,
                haat,
                inp,
                tones[ki],
                notes[ki],
            ))
            ki += 1
    assert ki == kids_n, f"Decoded {ki} != {kids_n}"
    return rows


def update_bundled_catalog(catalog_dir: Path, cache_dir: Path, new_version: Optional[str], workers: int = 16) -> None:
    """Enrich existing assets/catalog/*.bin with USGS 3DEP HAAT and repack."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from build_catalog import pack

    cat_path = catalog_dir / "catalog.json"
    cat = json.loads(cat_path.read_text("utf-8"))
    sources = cat["sources"]

    state_rows: dict[str, list[tuple]] = {}
    state_fips: dict[str, list[str]] = {}
    all_rows: list[tuple] = []
    row_state_slices: list[tuple[str, int, int]] = []

    for st in cat["states"]:
        code = st["code"]
        bin_path = catalog_dir / f"{code}.bin"
        fips_order = [c[0] for c in st["counties"]]
        rows = decode_state_bin(bin_path.read_bytes(), fips_order)
        state_fips[code] = fips_order
        start = len(all_rows)
        all_rows.extend(rows)
        row_state_slices.append((code, start, len(all_rows)))

    enriched, summary = enrich_rows_with_usgs_haat(all_rows, sources, cache_dir, workers=workers)

    total_before = sum(st["bytes"] for st in cat["states"])
    total_after = 0
    for st, (code, start, end) in zip(cat["states"], row_state_slices):
        assert st["code"] == code
        srows = enriched[start:end]
        assert len(srows) == st["count"], f"{code}: count mismatch {len(srows)} != {st['count']}"
        z = pack(srows, state_fips[code])
        (catalog_dir / f"{code}.bin").write_bytes(z)
        st["bytes"] = len(z)
        total_after += len(z)

    if new_version:
        cat["version"] = new_version
    cat_path.write_text(json.dumps(cat, separators=(",", ":"), ensure_ascii=False))
    print(f"Repacked {len(cat['states'])} states: {total_before/1e6:.2f} MB -> {total_after/1e6:.2f} MB (delta {(total_after-total_before)/1e3:+.1f} KB)")
    if new_version:
        print(f"Bumped catalog version to {new_version}")


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--update-bundled", type=Path, help="Path to assets/catalog directory to enrich in-place")
    p.add_argument("--elevation-cache", type=Path, required=True, help="Directory for cached .z16 tiles")
    p.add_argument("--bump-version", type=str, default=None, help="New catalog version string")
    p.add_argument("--workers", type=int, default=16, help="Concurrent tile downloads")
    args = p.parse_args()
    if args.update_bundled:
        update_bundled_catalog(args.update_bundled, args.elevation_cache, args.bump_version, workers=args.workers)


if __name__ == "__main__":
    main()
