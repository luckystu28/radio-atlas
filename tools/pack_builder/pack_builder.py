#!/usr/bin/env python3
"""Build compressed per-state / per-county SQLite packs for Radio Atlas.

Examples:
  python3 tools/pack_builder/pack_builder.py \\
      --input assets/sample/radio_reference_sample.csv \\
      --out tools/pack_builder/out

  python3 tools/pack_builder/pack_builder.py \\
      --input /data/fcc_uls_fr.csv --delimiter '|' --out /data/packs
"""

from __future__ import annotations

import argparse
import csv
import json
import sqlite3
import zipfile
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

SCHEMA = """
CREATE TABLE IF NOT EXISTS frequencies (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  frequency_hz REAL NOT NULL,
  input_frequency_hz REAL,
  offset_hz REAL,
  mode TEXT NOT NULL,
  tone TEXT,
  dpl TEXT,
  nac TEXT,
  color_code TEXT,
  callsign TEXT,
  licensee TEXT,
  agency TEXT,
  service_type TEXT NOT NULL,
  state_code TEXT NOT NULL,
  county_name TEXT NOT NULL,
  county_fips TEXT NOT NULL,
  latitude REAL,
  longitude REAL,
  erp_watts REAL,
  haat_meters REAL,
  source TEXT,
  pack_id TEXT,
  notes TEXT,
  city TEXT,
  is_favorite INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_freq_state_county_hz_svc
  ON frequencies(state_code, county_fips, frequency_hz, service_type);
CREATE TABLE IF NOT EXISTS manifest (
  key TEXT PRIMARY KEY,
  value TEXT
);
"""

ALIASES = {
    "frequency": ["frequency", "frequency_hz", "frequency_mhz", "output frequency", "freq", "rx frequency"],
    "input_frequency": ["input frequency", "input_frequency_hz", "tx frequency"],
    "offset": ["offset", "offset_hz"],
    "mode": ["mode", "modulation", "emission"],
    "tone": ["tone", "pl", "ctcss"],
    "callsign": ["callsign", "call sign", "call_sign"],
    "licensee": ["licensee", "name"],
    "agency": ["agency", "description", "alpha tag"],
    "service_type": ["service_type", "service", "category"],
    "state_code": ["state_code", "state", "st"],
    "county_name": ["county_name", "county"],
    "county_fips": ["county_fips", "fips"],
    "latitude": ["latitude", "lat"],
    "longitude": ["longitude", "lon", "long", "lng"],
    "erp_watts": ["erp_watts", "erp", "power"],
    "haat_meters": ["haat_meters", "haat", "haat_m"],
    "city": ["city", "location"],
    "notes": ["notes", "comment"],
}


def norm(value: str) -> str:
    return value.strip().lower().replace("_", " ").replace("-", " ")


def map_headers(headers: list[str]) -> dict[str, str]:
    mapped = {}
    normalized = {h: norm(h) for h in headers}
    for field, aliases in ALIASES.items():
        for header in headers:
            if normalized[header] in aliases:
                mapped[field] = header
                break
    return mapped


def parse_freq_hz(raw: str | None) -> float | None:
    if not raw:
        return None
    cleaned = "".join(ch for ch in raw if ch.isdigit() or ch in ".-")
    if not cleaned:
        return None
    value = float(cleaned)
    if value > 1_000_000:
        return value
    if value > 1000:
        return value * 1_000
    return value * 1_000_000


def read_rows(path: Path, delimiter: str | None) -> list[dict]:
    text = path.read_text(encoding="utf-8", errors="replace")
    sample = text.splitlines()[0] if text else ""
    delim = delimiter or ("|" if sample.count("|") > sample.count(",") else ",")
    reader = csv.DictReader(text.splitlines(), delimiter=delim)
    mapping = map_headers(reader.fieldnames or [])
    records = []
    for row in reader:
        def get(field: str) -> str | None:
            column = mapping.get(field)
            if not column:
                return None
            value = (row.get(column) or "").strip()
            return value or None

        freq = parse_freq_hz(get("frequency"))
        if freq is None:
            continue
        records.append(
            {
                "frequency_hz": freq,
                "input_frequency_hz": parse_freq_hz(get("input_frequency")),
                "offset_hz": None,
                "mode": get("mode") or "FM",
                "tone": get("tone"),
                "dpl": None,
                "nac": None,
                "color_code": None,
                "callsign": get("callsign"),
                "licensee": get("licensee"),
                "agency": get("agency"),
                "service_type": get("service_type") or "Business/Industrial",
                "state_code": (get("state_code") or "").upper(),
                "county_name": get("county_name") or "",
                "county_fips": get("county_fips") or "",
                "latitude": float(get("latitude")) if get("latitude") else None,
                "longitude": float(get("longitude")) if get("longitude") else None,
                "erp_watts": float(get("erp_watts")) if get("erp_watts") else None,
                "haat_meters": float(get("haat_meters")) if get("haat_meters") else None,
                "source": path.name,
                "notes": get("notes"),
                "city": get("city"),
            }
        )
    return records


def write_pack(path: Path, records: list[dict], pack_id: str, version: str) -> None:
    if path.exists():
        path.unlink()
    conn = sqlite3.connect(path)
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.executescript(SCHEMA)
    conn.executemany(
        """
        INSERT INTO frequencies (
          frequency_hz, input_frequency_hz, offset_hz, mode, tone, dpl, nac, color_code,
          callsign, licensee, agency, service_type, state_code, county_name, county_fips,
          latitude, longitude, erp_watts, haat_meters, source, pack_id, notes, city
        ) VALUES (
          :frequency_hz, :input_frequency_hz, :offset_hz, :mode, :tone, :dpl, :nac, :color_code,
          :callsign, :licensee, :agency, :service_type, :state_code, :county_name, :county_fips,
          :latitude, :longitude, :erp_watts, :haat_meters, :source, :pack_id, :notes, :city
        )
        """,
        [{**record, "pack_id": pack_id} for record in records],
    )
    conn.execute("INSERT INTO manifest(key, value) VALUES (?, ?)", ("pack_id", pack_id))
    conn.execute("INSERT INTO manifest(key, value) VALUES (?, ?)", ("version", version))
    conn.execute(
        "INSERT INTO manifest(key, value) VALUES (?, ?)",
        ("generated_at", datetime.now(timezone.utc).isoformat()),
    )
    conn.execute(
        "INSERT INTO manifest(key, value) VALUES (?, ?)",
        ("record_count", str(len(records))),
    )
    conn.commit()
    conn.close()


def zip_pack(sqlite_path: Path, zip_path: Path, manifest: dict) -> None:
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.write(sqlite_path, arcname="frequencies.sqlite")
        zf.writestr("manifest.json", json.dumps(manifest, indent=2))


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Radio Atlas offline packs")
    parser.add_argument("--input", required=True, help="CSV / ULS dump")
    parser.add_argument("--out", default="tools/pack_builder/out")
    parser.add_argument("--delimiter", default=None)
    parser.add_argument("--version", default="1.0.0")
    parser.add_argument("--by", choices=["county", "state", "both"], default="both")
    args = parser.parse_args()

    records = read_rows(Path(args.input), args.delimiter)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    groups: dict[str, list[dict]] = defaultdict(list)
    if args.by in ("county", "both"):
        for record in records:
            key = f"{record['state_code']}-{record['county_fips'] or record['county_name'] or 'UNK'}"
            groups[key].append(record)
    if args.by in ("state", "both"):
        for record in records:
            groups[f"state-{record['state_code'] or 'UNK'}"].append(record)

    index = []
    for pack_id, pack_records in sorted(groups.items()):
        sqlite_path = out / f"{pack_id}.sqlite"
        zip_path = out / f"{pack_id}.zip"
        write_pack(sqlite_path, pack_records, pack_id, args.version)
        manifest = {
            "pack_id": pack_id,
            "version": args.version,
            "record_count": len(pack_records),
            "bytes": sqlite_path.stat().st_size,
        }
        zip_pack(sqlite_path, zip_path, manifest)
        index.append(manifest)
        print(f"Wrote {zip_path} ({len(pack_records)} records)")

    (out / "index.json").write_text(json.dumps(index, indent=2))
    print(f"Built {len(index)} packs from {len(records)} rows")


if __name__ == "__main__":
    main()
