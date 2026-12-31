<p align="center">
  <img src="assets/logo/radio_atlas_logo.png" alt="Radio Atlas logo" width="112">
</p>

<h1 align="center">Radio Atlas</h1>

<p align="center">An offline-first Flutter app for exploring US radio frequencies and generating radio presets.</p>

<p align="center">
  <a href="https://github.com/luckystu28/radio-atlas/actions/workflows/ci.yml"><img src="https://github.com/luckystu28/radio-atlas/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue.svg" alt="GPL-3.0 license"></a>
</p>

Radio Atlas helps scanner listeners, amateur radio operators, and SDR users find what's on the air in any US state or county. It runs on Android and iOS and comes with **947,536 channels** covering **all 50 states, the District of Columbia, and 3,143 counties**. Search frequencies, view transmitters on a map, keep channels available offline, and export them to your radio.

<p align="center">
  <img src="docs/screenshots/explore.png" alt="Explore frequencies in Pennsylvania" width="23%">
  <img src="docs/screenshots/detail-sheet.png" alt="Channel details" width="23%">
  <img src="docs/screenshots/offline-packs.png" alt="Offline packs by state and county" width="23%">
  <img src="docs/screenshots/presets.png" alt="Radio preset generator" width="23%">
</p>

<p align="center">
  <img src="docs/screenshots/1.3.0/themes-grid.png" alt="Explore in all six Radio Atlas themes" width="80%">
</p>

## Features

- **Search by state and county**: search by agency, callsign, city, or frequency, filter by service, and save favorites. The SQLite catalog uses WAL mode, composite indexes, FTS5 search, an R-tree, and pagination to handle large datasets.
- **Map and estimated range**: see clustered transmitters and estimated coverage rings based on your GPS location or a dropped pin. Uses the public-domain USGS Topo map.
- **Offline packs**: save a county, a whole state, or your own imported pack. Pause, resume, and delete packs, cache map tiles, and monitor storage usage.
- **Strict Offline Mode**: block all outbound HTTP requests, including map tiles.
- **Imports and exports**: import CSV, JSON, CHIRP CSV, and SQLite packs. Generate programming files for handheld radios, scanners, and SDR software.
- **Glass themes**: choose Sunset Glass, Aqua Glass, Midnight Violet, Ember, AMOLED Black or Daylight in Settings > Appearance. Sunset Glass and Aqua Glass also have light variants. Waves hold still when reduced motion is enabled.

The first launch unpacks the bundled catalog and needs about 400 MB of free storage. Frequency data is a snapshot and may be incomplete or out of date. FCC license records do not include tones, talkgroups, or encryption details. Range rings are estimates; do not rely on the app for emergency communications.

## Get started

Install [Flutter](https://docs.flutter.dev/get-started/install) (tested with **3.50.4**, stable channel) and the Android SDK, or Xcode on macOS for iOS. Run `flutter doctor` to check your setup.

```bash
git clone https://github.com/luckystu28/radio-atlas.git
cd radio-atlas
flutter pub get
flutter run
```

### Build

```bash
# Android debug APK
flutter build apk --debug

# Android release APKs, split by ABI
flutter build apk --release --split-per-abi

# iOS (macOS with Xcode required)
flutter build ios --release --no-codesign
```

APKs are written to `build/app/outputs/flutter-apk/`. Release Android builds are signed only with the upload key, read from the gitignored `android/key.properties` file or the path in `KEY_PROPERTIES_PATH` (or Gradle property `-PradioAtlasKeyProperties`). Release builds fail if this configuration is missing or incomplete. Debug and profile builds do not need it. Keep the properties file and keystore out of version control.

iOS uses location permission for the "receivable" filter. Android requests fine/coarse location and internet access; internet access is unused while Strict Offline Mode is on.

### Analyze and test

```bash
flutter analyze
flutter test
```

Linux test runners need a system SQLite library. If tests cannot load SQLite on Debian or Ubuntu, install it with `sudo apt-get install libsqlite3-dev`.

## Data sources

The bundled catalog is built from FCC ULS and FM/AM broadcast data, NOAA/NWS Weather Radio, OurAirports, HearHam, the US Census Bureau, and published nationwide allocations. See [DATA_SOURCES.md](DATA_SOURCES.md) for each source's license or terms and its contribution.

To rebuild the bundled catalog, follow [tools/catalog/README.md](tools/catalog/README.md). The raw source downloads are not included in this repository.

## Build your own packs

Turn FCC ULS or RadioReference-style CSV dumps into compressed SQLite packs that the app can import:

```bash
python3 tools/pack_builder/pack_builder.py \
  --input /path/to/uls_or_rr.csv \
  --delimiter '|' \
  --out tools/pack_builder/out
```

See [tools/pack_builder/README.md](tools/pack_builder/README.md) for output details and run the script with `--help` for all options.

## Architecture

```
lib/
  core/           RF math, geo helpers, theme, strict-offline network gate
  data/db/        SQLite schema, WAL pragmas, FTS5, R-tree, pagination
  data/importers/ CSV / JSON / SQLite / CHIRP
  data/packs/     pack manager + tile cache
  data/presets/   radio programming file generator
  features/       Explore, Map, Offline Packs, Import & Settings, Presets
tools/
  pack_builder/   CLI that turns ULS/CSV dumps into per-state/county packs
  catalog/        builds the bundled catalog from public data
```

Local storage lives under the app documents directory:

- `radio_atlas.sqlite` — catalog (WAL, FTS5, R-tree)
- `tiles/` — offline map tiles
- `packs/` — installed pack files
- `exports/` — generated radio preset files

The launcher icons are generated from `assets/logo/radio_atlas_logo.svg` by `tools/make_icons.py`, which requires Pillow.

## Radio preset formats

| Format | Use |
| --- | --- |
| CHIRP CSV | Baofeng, BTech, Quansheng, Tidradio, Yaesu, Icom, Kenwood |
| Uniden Sentinel / Favorites CSV | SDS100, SDS200, BCD436HP, BCD536HP |
| Whistler / EZ Scan CSV | TRX-1, TRX-2, WS1080 |
| DMR codeplug CSV | AnyTone / OpenGD77-style channel lists |
| SDR# XML, SDR++ JSON/CSV | SDR frequency managers |

CHIRP exports use the official unquoted header with `Location` first, plus duplex/offset/tone mapping. Dual-band HT filtering keeps 136–174 MHz and 400–520 MHz unless you choose another band filter.

## RF range model

Range rings use transmitter ERP and HAAT, receiver antenna/height/sensitivity, frequency band, and a terrain preset (Urban / Suburban / Rural / Line-of-Sight). The estimator combines radio horizon with free-space path loss, Okumura-Hata (VHF/UHF), or Egli, then reports distance, bearing, and reception class from GPS or a dropped pin.

## Contributing

Bug reports, feature requests, and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) before getting started, or [open an issue](https://github.com/luckystu28/radio-atlas/issues/new/choose).

## License

Radio Atlas is licensed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE) for the full text. Bundled data, map tiles, and fonts remain subject to their respective terms; see [DATA_SOURCES.md](DATA_SOURCES.md).

## Android backup

Android Auto Backup and device-to-device transfer back up only app settings
(SharedPreferences) and a small snapshot of favorite channels
(`app_flutter/radio_atlas_favorites.json`, limited to 10 MB). The catalog database,
downloaded state packs, map tile cache, staging files, and exported files are
excluded by `android/app/src/main/res/xml/backup_rules.xml` (Android 11 and
earlier) and `data_extraction_rules.xml` (Android 12 and later).

On first launch after a restore, favorite channels are restored as individual
favorites, and states can be downloaded again. Presets are generated on demand;
files that the user exported are not included in the backup. Imported channels
that are not favorites are not backed up.
