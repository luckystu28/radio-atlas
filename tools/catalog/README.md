# Bundled catalog

Turns public data into `assets/catalog/`: one compressed file per state, one for
nationwide channels (`US.bin`) and `catalog.json` with every state and county.

Put these in one folder, with the data date in a file named `VERSION`:

| File | Source |
| --- | --- |
| `2021_Gaz_counties_national.zip`, `cb_2021_us_county_500k.zip` | US Census. 2021 is the last release with Connecticut's eight counties, which FCC records still use. |
| `l_LMpriv.zip`, `l_coast.zip` unzipped to `uls/lm`, `uls/coast` | data.fcc.gov/download/pub/uls/complete |
| `fcc/XX-fm.txt`, `fcc/XX-am.txt` | transition.fcc.gov fmq and amq, `list=4`, per state |
| `ccl.js` | weather.gov/source/nwr/JS/CCL.js |
| `airports.csv`, `airport-frequencies.csv`, `navaids.csv` | OurAirports |
| `hearham.json` | hearham.com/api/repeaters/v1 |
| `nif.txt` | pdftotext -layout of the CISA NIFOG 1.6.1A |
| `marine.html` | [USCG NAVCEN U.S. VHF channel table](https://www.navcen.uscg.gov/us-vhf-channel-information) |

```bash
pip install shapely pyshp numpy
python uls_extract.py DATA/uls/lm DATA/lm.pkl
python uls_extract.py DATA/uls/coast DATA/coast.pkl
python build_catalog.py --data DATA --out ../../assets/catalog
```

Kept: active licences only. For public safety and business licences, base and
repeater channels at each site. Public safety licences with no base station keep
their fixed or mobile channels. Left out: business mobile-only licences, licences
with no US county, and anything above 1 GHz.
