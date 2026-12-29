# Radio Atlas pack builder

Turn FCC ULS or RadioReference-style CSV dumps into compressed SQLite packs the mobile app can sideload.

```bash
python3 tools/pack_builder/pack_builder.py \
  --input /path/to/uls_or_rr.csv \
  --delimiter '|' \
  --out tools/pack_builder/out
```

Each pack is a `.sqlite` file plus a `.zip` containing `frequencies.sqlite` and `manifest.json`. Import the SQLite file from **Import & Settings** in the app. The schema matches the on-device catalog: WAL-friendly tables, county FIPS, coordinates, ERP, and HAAT.

The builder streams CSV rows and writes one pack per county and/or state, so multi-GB national dumps stay manageable.
