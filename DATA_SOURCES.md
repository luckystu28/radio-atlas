# Data sources

Radio Atlas 1.4.2 bundles the index and nationwide channels (255 records) from catalog version **2026.12.29** as `assets/catalog/catalog.json` and `assets/catalog/US.bin`. State data is downloaded on demand when you choose a state. The data is filtered, normalized, assigned to counties, and compressed by [tools/catalog/build_catalog.py](tools/catalog/build_catalog.py). None of these organizations endorses Radio Atlas.

Works of the US federal government are generally in the public domain in the United States (17 U.S.C. § 105). See the linked terms of each agency below.

| Source | Records | Contributes | License / terms |
| --- | ---: | --- | --- |
| [FCC Universal Licensing System](https://www.fcc.gov/uls) | 887,183 | Active private land mobile and coastal licenses: public safety, business, aviation, and marine stations | US government work, public domain. [FCC Open Data Plan](https://www.fcc.gov/sites/default/files/FCC-Open-Data-Plan-071425-cgb.pdf); [USA.gov government copyright](https://www.usa.gov/government-copyright) |
| [FCC FM query](https://transition.fcc.gov/fcc-bin/fmq) and [AM query](https://transition.fcc.gov/fcc-bin/amq) | 26,141 | Licensed FM and AM broadcast stations, translators, and low-power FM | US government work, public domain. [FCC Open Data Plan](https://www.fcc.gov/sites/default/files/FCC-Open-Data-Plan-071425-cgb.pdf); [USA.gov government copyright](https://www.usa.gov/government-copyright) |
| [OurAirports](https://ourairports.com/data/) | 15,061 | Airport, tower, ATIS, and navigation beacon frequencies | Public domain, as stated on the [OurAirports data page](https://ourairports.com/data/) |
| [HearHam](https://hearham.com/repeaters) | 12,449 | Operational amateur radio repeaters and nodes, including modes, offsets, and PL/CTCSS, DCS, colour-code and NAC tones (encode and decode) where available | HearHam states that its listing is "Free to use and free to use in your application" and that its JSON API can be downloaded for offline or online applications. See [HearHam repeater listing](https://hearham.com/repeaters), [HearHam terms](https://hearham.com/terms), and the [dated permission record](docs/legal/hearham-permission-2026-12-30.md) |
| [NOAA / National Weather Service](https://www.weather.gov/nwr/) | 6,447 | NOAA Weather Radio transmitters and the counties each one serves | US government work, public domain. [NWS disclaimer](https://www.weather.gov/disclaimer) |
| Nationwide allocations | 255 | FRS, GMRS, MURS, CB, weather, and aviation channels; public safety interoperability channels; US marine VHF channels | See the individual sources below |
| [US Census Bureau](https://www.census.gov/geographies/reference-files/time-series/geo/gazetteer-files.html) | — | 2021 county gazetteer and cartographic boundary files: state and county names, FIPS codes, centers, and boundaries | US government work, public domain. [USA.gov government copyright](https://www.usa.gov/government-copyright) |

## Nationwide allocations

- **FCC Part 95 and other standard allocations**: [47 CFR Part 95](https://www.ecfr.gov/current/title-47/chapter-I/subchapter-D/part-95) provides FRS, GMRS, MURS, and CB channels. Standard NOAA Weather Radio and aviation channels are also included. Federal regulations are public domain; see [FCC Open Data Plan](https://www.fcc.gov/sites/default/files/FCC-Open-Data-Plan-071425-cgb.pdf); [USA.gov government copyright](https://www.usa.gov/government-copyright).
- **National Interoperability Field Operations Guide (NIFOG) 1.6.1A**: US Department of Homeland Security / CISA interoperability channels. [DHS field operations guides](https://www.dhs.gov/publication/fog-documents); [USA.gov government copyright](https://www.usa.gov/government-copyright).
- **US Coast Guard marine VHF channels**: channel numbers and frequencies from the [US Coast Guard Navigation Center (NAVCEN), U.S. VHF Channel Information](https://www.navcen.uscg.gov/us-vhf-channel-information). See [USA.gov government copyright](https://www.usa.gov/government-copyright).

## Elevation (HAAT)

- **USGS 3D Elevation Program (3DEP)**: 1-arc-second digital elevation models (public domain), used at catalog build time to compute Height Above Average Terrain (HAAT) along 8 radials (3–16 km) for HearHam repeaters/nodes and FCC rows missing HAAT. Raw elevation tiles are not bundled in the app. [USGS 3DEP](https://www.usgs.gov/3d-elevation-program); [USGS copyrights and credits](https://www.usgs.gov/information-policies-and-instructions/copyrights-and-credits).

## Maps

Map tiles are loaded while the app is in use or cached on the user's device. They are not included in this repository's catalog.

- **USGS Topo**: [USGS National Map](https://www.usgs.gov/programs/national-geospatial-program/national-map), the default map and the source used for offline pack downloads. [USGS copyrights and credits](https://www.usgs.gov/information-policies-and-instructions/copyrights-and-credits).
- **Map coverage**: USGS Topo is the only map layer included in Radio Atlas. [USGS Imagery](https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer) was not included because, as of December 30, 2026, its service description states that its 10-meter Alaska SPOT imagery is not available for direct download due to license restrictions.

## Fonts

- **Inter**: Copyright 2016 The Inter Project Authors. SIL Open Font License 1.1; see [assets/fonts/Inter-OFL.txt](assets/fonts/Inter-OFL.txt).
- **JetBrains Mono**: Copyright 2020 The JetBrains Mono Project Authors. SIL Open Font License 1.1; see [assets/fonts/JetBrainsMono-OFL.txt](assets/fonts/JetBrainsMono-OFL.txt).

## Reuse

The GPL-3.0 license for Radio Atlas covers the project's software. Third-party data and assets remain under the licenses and terms listed above. If you redistribute the catalog, retain attribution to these sources. Data that users import themselves is the user's responsibility and is not part of this repository.
