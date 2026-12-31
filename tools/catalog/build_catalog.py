"""Build the bundled Radio Atlas catalog from public data.

Inputs (see README.md in this folder) live in --data. Nothing here invents a
channel: every row comes from a licence, a station list, or a published
nationwide allocation. Rows that can't be tied to a US county are dropped.
"""
import argparse, csv, json, pickle, re, struct, sys, zipfile, zlib
from collections import Counter, defaultdict
from html.parser import HTMLParser
from pathlib import Path

import shapefile
from shapely.geometry import Point, shape
from shapely.strtree import STRtree

sys.path.insert(0, str(Path(__file__).parent))
from uls_extract import PS, group

STATES = """AL|Alabama AK|Alaska AZ|Arizona AR|Arkansas CA|California CO|Colorado CT|Connecticut DE|Delaware
DC|District_of_Columbia FL|Florida GA|Georgia HI|Hawaii ID|Idaho IL|Illinois IN|Indiana IA|Iowa KS|Kansas
KY|Kentucky LA|Louisiana ME|Maine MD|Maryland MA|Massachusetts MI|Michigan MN|Minnesota MS|Mississippi
MO|Missouri MT|Montana NE|Nebraska NV|Nevada NH|New_Hampshire NJ|New_Jersey NM|New_Mexico NY|New_York
NC|North_Carolina ND|North_Dakota OH|Ohio OK|Oklahoma OR|Oregon PA|Pennsylvania RI|Rhode_Island
SC|South_Carolina SD|South_Dakota TN|Tennessee TX|Texas UT|Utah VT|Vermont VA|Virginia WA|Washington
WV|West_Virginia WI|Wisconsin WY|Wyoming""".split()
STATES = {s[:2]: s[3:].replace("_", " ") for s in STATES}
SERVICES = ["Public Safety", "Amateur/Ham", "Broadcast FM/AM", "GMRS/FRS", "Aviation", "Marine",
            "NOAA Weather", "Business/Industrial", "CB/MURS"]
SOURCES = ["FCC ULS", "FCC FM Query", "FCC AM Query", "NOAA/NWS", "OurAirports", "HearHam", "National allocation"]


def clean(v, n=60):
    return re.sub(r"\s+", " ", (v or "").replace("\x00", "")).strip()[:n]


def key(name):
    n = re.sub(r"[^a-z]", "", name.lower().replace("saint", "st"))
    return re.sub(r"(county|parish|borough|censusarea|municipality|cityandborough)$", "", n)


class Counties:
    def __init__(self, data):
        z = zipfile.ZipFile(data / "2021_Gaz_counties_national.zip")
        rows = [l.split("\t") for l in z.read(z.namelist()[0]).decode("utf-8", "replace").splitlines()[1:]]
        self.info = {}
        for r in rows:
            r = [x.strip() for x in r]
            if r[0] in STATES:
                self.info[r[1]] = dict(state=r[0], name=r[3], lat=float(r[8]), lon=float(r[9]))
        sf = shapefile.Reader(str(data / "cb_2021_us_county_500k.zip"))
        self.geom, self.ids = [], []
        for sr in sf.iterShapeRecords():
            g = sr.record["GEOID"]
            if g in self.info:
                geo = shape(sr.shape.__geo_interface__)
                self.geom.append(geo); self.ids.append(g)
                b = geo.bounds
                self.info[g]["box"] = [round(b[1], 4), round(b[3], 4), round(b[0], 4), round(b[2], 4)]
        # Aleutians West crosses the date line; keep the box on the US side.
        if "02016" in self.info:
            self.info["02016"]["box"][3] = -164.0; self.info["02016"]["box"][2] = -180.0
        self.tree = STRtree(self.geom)
        self.names = {}
        for g, i in self.info.items():
            k = (i["state"], key(i["name"]))
            # "Baltimore city" and "Baltimore County" share a key; the county wins.
            if k not in self.names or not i["name"].endswith("city"):
                self.names[k] = g
            self.names[(i["state"], re.sub(r"[^a-z]", "", i["name"].lower()))] = g
        self.cache = {}

    def at(self, lat, lon, max_deg=0.35):
        if lat is None or lon is None: return None
        k = (round(lat, 4), round(lon, 4))
        if k in self.cache: return self.cache[k]
        p = Point(lon, lat); out = None
        for i in self.tree.query(p):
            if self.geom[i].covers(p): out = self.ids[i]; break
        if out is None:
            i = self.tree.nearest(p)
            if self.geom[i].distance(p) <= max_deg: out = self.ids[i]
        self.cache[k] = out
        return out

    def named(self, state, name):
        if not name: return None
        raw = re.sub(r"[^a-z]", "", name.lower())
        return self.names.get((state, raw)) or self.names.get((state, key(name)))


def row(fips, hz, service, source, mode, call="", name="", city="", lat=None, lon=None, erp=None, haat=None,
        inp=None, tone="", notes=""):
    return (fips, SERVICES.index(service), clean(name), clean(call, 14), SOURCES.index(source), clean(city, 40),
            None if lat is None else round(lat, 4), None if lon is None else round(lon, 4),
            int(hz), mode, None if not erp or erp <= 0 else (round(erp, 1) if erp < 10 else round(erp)),
            None if haat is None else int(round(haat)), int(inp) if inp else None, tone, clean(notes, 90))


# --- HearHam access tones (CTCSS / DCS / colour code / NAC / RAN) -----------------
CTCSS = [67.0, 69.3, 71.9, 74.4, 77.0, 79.7, 82.5, 85.4, 88.5, 91.5, 94.8, 97.4,
    100.0, 103.5, 107.2, 110.9, 114.8, 118.8, 123.0, 127.3, 131.8, 136.5, 141.3,
    146.2, 151.4, 156.7, 159.8, 162.2, 165.5, 167.9, 171.3, 173.8, 177.3, 179.9,
    183.5, 186.2, 189.9, 192.8, 196.6, 199.5, 203.5, 206.5, 210.7, 218.1, 225.7,
    229.1, 233.6, 241.8, 250.3, 254.1]

def _ctcss(v):
    best = min(CTCSS, key=lambda t: abs(t - v))
    return best if abs(best - v) <= 0.15 else None

def parse_access(raw):
    """Return a list of access codes found in one HearHam encode/decode value.
    Each item is ('ctcss', 100.0) | ('dcs', '023') | ('cc', 1) | ('nac', '293') | ('ran', 1)."""
    s = (raw or "").replace("\xa0", " ").strip()
    if not s:
        return []
    s = s.replace(",", ".")
    found = []
    # Digital access codes first, removed from the string so their digits aren't read as CTCSS.
    def take(pattern, kind, conv=lambda x: x):
        nonlocal s
        for m in re.finditer(pattern, s, re.I):
            found.append((kind, conv(m.group(1))))
        s = re.sub(pattern, " ", s, flags=re.I)
    take(r"\bNAC\s*(\d{3})\b", "nac")
    take(r"\bCC\s*(\d{1,2})\b", "cc", int)
    take(r"\bRAN\s*(\d{1,2})\b", "ran", int)
    take(r"\b(?:DCS|DPL)\s*(\d{2,3})\s*N?\b", "dcs", lambda x: x.zfill(3))
    take(r"\bD(\d{3})\b", "dcs")
    # A leading "$" marks a price or note, not a tone (e.g. "$145").
    for m in re.finditer(r"(?<![\d.$])(\d{2,3}(?:\.\d+)?|\.\d+)(?![\d])", s):
        v = float(m.group(1))
        if v < 1 and m.group(1).startswith("."):
            v *= 1000  # ".123" means 123.0
        if re.fullmatch(r"0[0-7][0-7]", m.group(1)) and m.group(1) != "000":
            # Bare octal DCS code written with a leading zero, e.g. "023", "065", "071".
            # Checked before the CTCSS fallback so "065" isn't kept as a bogus 65.0 Hz tone.
            found.append(("dcs", m.group(1)))
            continue
        t = _ctcss(v)
        if t is not None:
            found.append(("ctcss", t))
        elif 60 <= v <= 260:
            found.append(("ctcss", round(v, 1)))  # non-standard CTCSS, kept as listed
    # keep order, drop duplicates
    out = []
    for f in found:
        if f not in out:
            out.append(f)
    return out

def fmt(code):
    kind, v = code
    if kind == "ctcss": return f"{v:.1f}"
    if kind == "dcs": return f"DPL {v}"
    if kind == "cc": return f"CC {v}"
    if kind == "nac": return f"NAC {v}"
    if kind == "ran": return f"RAN {v}"
    raise ValueError(kind)

def tone_codes(codes):
    return [c for c in codes if c[0] in ("ctcss", "dcs")]

def encode_tone_field(encode_raw, decode_raw):
    """Build the stored tone string.
    Legacy-compatible: a single encode tone stays '100.0' / 'DPL 023'.
    'E|D' stores encode and decode when they differ; '|D' means decode only.
    Several codes on one side are joined with '/'. Non-tone access codes (CC, NAC, RAN) follow after ';'."""
    enc_all, dec_all = parse_access(encode_raw), parse_access(decode_raw)
    enc, dec = tone_codes(enc_all), tone_codes(dec_all)
    extras = []
    for c in enc_all + dec_all:
        if c[0] not in ("ctcss", "dcs") and c not in extras:
            extras.append(c)
    left = "/".join(fmt(c) for c in enc)
    right = "/".join(fmt(c) for c in dec)
    if right and right != left:
        main = f"{left}|{right}"
    else:
        main = left
    if not main and extras:
        main = ""
    tail = "/".join(fmt(c) for c in extras)
    if tail:
        return f"{main};{tail}" if main else tail
    return main


def emission_mode(ems, hz):
    if any("A3E" in e for e in ems): return "AM"
    if any("F3E" in e or "G3E" in e for e in ems):
        wide = max((float(m[1] + "." + (m[2] or "0")) for e in ems if "3E" in e and (m := re.match(r"(\d+)K(\d?)", e))), default=11)
        return "FM" if wide >= 13.5 else "NFM"
    j = " ".join(ems)
    if re.search(r"7K60F", j): return "DMR"
    if re.search(r"8K10F1|8K70D1|9K80D7|8K40D1|9K70", j): return "P25"
    if re.search(r"4K00F|8K30F", j): return "NXDN"
    if re.search(r"2[01]K\dD[17]W", j): return "TETRA"
    if ems: return "Digital" if re.search(r"[FGD][1279]|W[17]", j) else "NFM"
    return "NFM"


ROLE = {"FB": "Base", "FB2": "Repeater", "FB4": "Community repeater", "FB6": "Private carrier base", "FB8": "Centralized trunked base",
        "FBC": "Interconnected base", "FXO": "Control/fixed", "FX1": "Control station", "FX": "Fixed", "MO": "Mobile"}


def uls(data, C, stats):
    out = {}
    recs = pickle.load(open(data / "lm.pkl", "rb"))
    base = {r[0] for r in recs if r[4].startswith("FB")}
    mobile = defaultdict(set)
    for r in recs:
        if r[4].startswith("MO"): mobile[r[0]].add(r[6])
    for r in recs:
        usi, call, code, name, cls, loc, hz, erp, watts, haat, ems = r[:11]
        svc = group(code)
        if hz > 1_000_000_000 or hz < 1_000_000: continue
        is_base = cls.startswith("FB")
        if not is_base and (usi in base or svc != "Public Safety"):
            stats["skipped: mobile/control side of a licence"] += 1; continue
        fips = C.at(loc[4], loc[5]) if loc[4] is not None else None
        if not fips: fips = C.named(loc[3], loc[2])
        if not fips: stats["skipped: no US county on the licence"] += 1; continue
        inp = None
        if cls.startswith(("FB2", "FB4", "FB6", "FB8", "FBC")):
            for lo, hi, off in ((450e6, 470e6, 5e6), (470e6, 512e6, 3e6), (769e6, 775e6, 30e6), (851e6, 869e6, -45e6), (935e6, 940e6, -39e6)):
                if lo <= hz < hi and int(hz + off) in mobile[usi]: inp = hz + off
        role = ROLE.get(cls, ROLE.get(cls[:3], ROLE.get(cls[:2], cls)))
        if cls.endswith("T") and cls != "FXOT": role += " (temporary)"
        parts = [role + (", trunked" if code[0] == "Y" or code == "SY" else "")]
        if loc[4] is None: parts.append("county-wide licence, no fixed site")
        if ems: parts.append("/".join(e for e in ems[:3]))
        k = (call, hz, fips, None if loc[4] is None else round(loc[4], 2), None if loc[5] is None else round(loc[5], 2))
        new = row(fips, hz, svc, "FCC ULS", emission_mode(ems, hz), call, name, loc[1], loc[4], loc[5],
                  erp or watts, haat, inp, "", " · ".join(parts))
        old = out.get(k)
        if old is None or (new[10] or 0) > (old[10] or 0): out[k] = new
    air = {"FA": "Aeronautical", "FAA": "Advisory", "FAB": "Weather broadcast", "FAC": "Airport control", "FAT": "Flight test",
           "FAS": "Aviation support", "GCO": "Ground comm outlet", "RCO": "Remote comm outlet", "RLB": "VOR", "RLL": "Localizer",
           "RNV": "Nav aid", "RLG": "Glide slope", "RLT": "Nav test", "SAR": "Search and rescue", "FLU": "Airport utility"}
    sea = {"FC": "Coast station", "FCL": "Coast station (limited)", "FCA": "Coast station", "FCU": "Coast station"}
    for r in pickle.load(open(data / "coast.pkl", "rb")):
        usi, call, code, name, cls, loc, hz, erp, watts, haat, ems = r[:11]
        svc = group(code)
        if hz > 1_000_000_000 or hz < 150_000: continue
        fips = C.at(loc[4], loc[5]) if loc[4] is not None else C.named(loc[3], loc[2])
        if not fips: stats["skipped: no US county on the licence"] += 1; continue
        role = next((d[c] for d in (air if svc == "Aviation" else sea,) for c in (cls, cls[:3], cls[:2]) if c in d), cls)
        mode = ("AM" if 108e6 <= hz <= 400e6 else "AM" if hz < 535e3 else "USB" if hz < 30e6 else "NFM") if svc == "Aviation" else ("USB" if hz < 30e6 else "FM")
        k = (call, hz, fips, None if loc[4] is None else round(loc[4], 2), None if loc[5] is None else round(loc[5], 2))
        out.setdefault(k, row(fips, hz, svc, "FCC ULS", mode, call, name, loc[1], loc[4], loc[5], erp or watts, haat, None, "",
                              role + (" · " + "/".join(ems[:2]) if ems else "")))
    return list(out.values())


def val(s):
    m = re.match(r"\s*(-?[\d.]+)", s or "")
    return float(m[1]) if m and m[1] not in ("-", ".") else None


def dms(p, i):
    d, m, s = (val(x) for x in p[i+1:i+4])
    if d is None: return None
    v = d + (m or 0)/60 + (s or 0)/3600
    return -v if p[i].strip() in ("S", "W") else v


def broadcast(data, C, stats):
    out = []
    kind = {"FM": "FM station", "FX": "FM translator", "FL": "Low-power FM", "FB": "FM booster", "FS": "FM auxiliary", "FR": "FM"}
    for st in STATES:
        seen = {}
        for line in open(data / "fcc" / f"{st}-fm.txt", encoding="latin-1"):
            p = line.split("|")
            if len(p) < 28 or p[9].strip() != "LIC" or p[12].strip() != "US": continue
            svc = p[3].strip()
            if svc == "FS": continue
            lat, lon, mhz = dms(p, 19), dms(p, 23), val(p[2])
            fips = C.at(lat, lon)
            if not fips or not mhz or not 87 < mhz < 109: continue
            seen[p[1].strip(), mhz, round(lat, 3), round(lon, 3)] = row(
                fips, round(mhz*1e6), "Broadcast FM/AM", "FCC FM Query", "WFM", p[1], p[27], p[10].title(), lat, lon,
                max((val(p[14]) or 0), (val(p[15]) or 0))*1000, val(p[16]) if val(p[16]) is not None else val(p[17]), None, "", kind.get(svc, svc))
        out += seen.values(); am = {}
        for line in open(data / "fcc" / f"{st}-am.txt", encoding="latin-1"):
            p = line.split("|")
            if len(p) < 28 or p[9].strip() != "LIC" or p[12].strip() != "US": continue
            lat, lon, khz = dms(p, 19), dms(p, 23), val(p[2])
            fips = C.at(lat, lon)
            if not fips or not khz or not 520 < khz < 1720: continue
            e = am.setdefault((p[1].strip(), khz), dict(p=p, lat=lat, lon=lon, fips=fips, pw={}))
            e["pw"][p[5].strip() or "DAY"] = val(p[14]) or 0
        for (call, khz), e in am.items():
            p = e["p"]; label = {"DAY": "day", "NIG": "night", "CRI": "critical hours", "UNL": "day and night"}
            out.append(row(e["fips"], round(khz*1e3), "Broadcast FM/AM", "FCC AM Query", "AM", call, p[27], p[10].title(), e["lat"], e["lon"],
                           max(e["pw"].values())*1000, None, None, "",
                           "AM station · " + ", ".join(f"{v:g} kW {label.get(k, k.lower())}" for k, v in e["pw"].items())))
    return out


def noaa(data, C, stats):
    txt = (data / "ccl.js").read_text("utf-8", "replace"); cols = defaultdict(dict)
    for m in re.finditer(r'^(\w+)\[(\d+)\] = "(.*?)";', txt, re.M): cols[int(m[2])][m[1]] = m[3].strip()
    out, sites = {}, set()
    for r in cols.values():
        fips = r.get("SAME", "")[-5:]; hz = val(r.get("FREQ"))
        if not hz or r.get("ST") not in STATES: continue
        if fips not in C.info: fips = C.named(r["ST"], r.get("COUNTY"))
        if not fips: stats["skipped: NOAA row without a county"] += 1; continue
        lat, lon = val(r.get("LAT")), val(r.get("LON"))
        if lon and lon > 0 and r["SITESTATE"] != "AK": lon = -lon
        if not lat or not lon: lat = lon = None
        sites.add((r["CALLSIGN"], hz))
        note = f"Serves {C.info[fips]['name']}"
        if r.get("STATUS", "NORMAL") not in ("NORMAL", ""): note += " · " + r["STATUS"].lower()
        out[fips, r["CALLSIGN"], hz] = row(fips, round(hz*1e6), "NOAA Weather", "NOAA/NWS", "NFM", r["CALLSIGN"],
            "NOAA Weather Radio " + r.get("SITENAME", ""), f"{r.get('SITELOC','')}, {r.get('SITESTATE','')}", lat, lon, val(r.get("PWR")), None, None, "", note)
    stats["info: distinct NOAA transmitters"] = len(sites)
    return list(out.values())


def airports(data, C, stats):
    out = {}
    ap = {r["id"]: r for r in csv.DictReader(open(data / "airports.csv", encoding="utf-8")) if r["iso_country"] == "US"}
    names = {"UNIC": "UNICOM", "TWR": "Tower", "GND": "Ground", "CNTR": "Center", "CLD": "Clearance delivery", "A/D": "Approach/Departure",
             "APP": "Approach", "DEP": "Departure", "FSS": "Flight service", "OPS": "Operations", "RDO": "Radio", "PMSV": "Pilot-to-metro", "PTD": "Pilot-to-dispatch"}
    for r in csv.DictReader(open(data / "airport-frequencies.csv" if (data / "airport-frequencies.csv").exists() else data / "freqs.csv", encoding="utf-8")):
        a = ap.get(r["airport_ref"]); mhz = val(r["frequency_mhz"])
        if not a or a["type"] == "closed" or not mhz: continue
        if not (108 <= mhz <= 137 or 138 <= mhz <= 174 or 225 <= mhz <= 400): stats["skipped: airport frequency out of band"] += 1; continue
        lat, lon = float(a["latitude_deg"]), float(a["longitude_deg"]); fips = C.at(lat, lon)
        if not fips: continue
        label = names.get(r["type"], r["type"]); d = clean(r["description"], 50)
        out[r["airport_ref"], mhz, label] = row(fips, round(mhz*1e6), "Aviation", "OurAirports", "NFM" if 138 <= mhz <= 174 else "AM", a["ident"], a["name"],
            a["municipality"], lat, lon, None, None, None, "", label + (f" · {d}" if d and d.lower() != label.lower() and d != r["type"] else ""))
    for r in csv.DictReader(open(data / "navaids.csv", encoding="utf-8")):
        khz = val(r["frequency_khz"])
        if r["iso_country"] != "US" or not khz or not (190 <= khz <= 535 or 108000 <= khz <= 118000) or r["type"] in ("TACAN", "DME"): continue
        lat, lon = float(r["latitude_deg"]), float(r["longitude_deg"]); fips = C.at(lat, lon)
        if fips: out["nav", r["id"]] = row(fips, round(khz*1e3), "Aviation", "OurAirports", "AM", r["ident"], f"{r['name']} {r['type']}", "", lat, lon, None, None, None, "", "Navigation beacon")
    return list(out.values())


def ham(data, C, stats):
    out = {}
    for r in json.load(open(data / "hearham.json")):
        hz, lat, lon = r["frequency"], r["latitude"], r["longitude"]
        if r["operational"] != 1 or not hz or not 28e6 <= hz <= 1.3e9 or not lat or not lon: continue
        if not (18 < lat < 72 and lon < -66 or lon > 172 and lat > 50): continue
        # Skip Canadian and Mexican callsigns near the border.
        fips = C.at(lat, lon, 0.05)
        if not fips or not re.match(r"^[AKNW]", r["callsign"] or ""): continue
        mode = {"DMR": "DMR", "D-STAR": "D-STAR", "DSTAR": "D-STAR", "P25": "P25", "NXDN": "NXDN", "YSF": "YSF", "YSF/FM": "FM", "P25/FM": "FM"}.get((r["mode"] or "").strip().upper(), "FM")
        # HearHam lists the tone the repeater transmits (encode) and the tone it
        # listens for (decode). Both are kept when they differ; DCS, colour
        # codes, NAC and RAN values are recognised too.
        tone = encode_tone_field(r["encode"], r["decode"])
        off = r["offset"] or 0
        note = "Node" if off == 0 else "Repeater"
        if r["group"]: note += " · " + r["group"]
        if r["restriction"]: note += " · " + r["restriction"]
        out[r["callsign"], hz, round(lat, 2), round(lon, 2)] = row(fips, hz, "Amateur/Ham", "HearHam", mode, r["callsign"], "", re.sub(r",?\s*USA$", "", r["city"] or ""),
            lat, lon, None, None, hz + off if off else None, tone, note)
    return list(out.values())


class MarineTable(HTMLParser):
    """Reads the U.S. VHF channel table published by USCG NAVCEN."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.rows = []
        self.stack = []

    def handle_starttag(self, tag, attrs):
        if tag == "table":
            self.stack.append({"rows": [], "row": None, "cell": None})
        elif not self.stack:
            return
        elif tag == "tr":
            self.stack[-1]["row"] = []
        elif tag in ("td", "th") and self.stack[-1]["row"] is not None:
            self.stack[-1]["cell"] = []

    def handle_data(self, data):
        if self.stack and self.stack[-1]["cell"] is not None:
            self.stack[-1]["cell"].append(data)

    def handle_endtag(self, tag):
        if not self.stack:
            return
        top = self.stack[-1]
        if tag in ("td", "th") and top["cell"] is not None:
            top["row"].append(" ".join("".join(top["cell"]).split()))
            top["cell"] = None
        elif tag == "tr" and top["row"] is not None:
            top["rows"].append(top["row"])
            top["row"] = None
        elif tag == "table":
            table = self.stack.pop()["rows"]
            headers = [h.lower() for row in table[:1] for h in row]
            if "ship transmit mhz" in headers and "ship receive mhz" in headers:
                for row in table[1:]:
                    if len(row) != 5:
                        raise ValueError("Unexpected marine VHF table row")
                    channel, _, tx, rx, use = row
                    if not re.fullmatch(r"AIS [12]|[0-9]{2,4}", channel):
                        raise ValueError("Unexpected marine VHF channel: " + channel)
                    if not re.fullmatch(r"--|[0-9]{3}[.][0-9]{3}", tx) or not re.fullmatch(r"[0-9]{3}[.][0-9]{3}", rx):
                        raise ValueError("Unexpected marine VHF frequency for " + channel)
                    self.rows.append((channel, tx, rx, use))


def national(data):
    out = []
    def add(mhz, svc, mode, name, note, inp=None, tone=""):
        out.append(row("00000", round(mhz*1e6), svc, "National allocation", mode, name, note, "", None, None, None, None, round(inp*1e6) if inp else None, tone, note))
    seen = set()
    for line in open(data / "nif.txt", encoding="utf-8", errors="replace"):
        m = re.search(r"\b((?:VCALL|VTAC|UCALL|UTAC|7CALL|7TAC|7GTAC|7MOB|7LAW|7FIRE|7MED|7DATA|7AG|8CALL|8TAC|LLAW|LFIRE)\d+D?|MED–\d+)\b(.*)", line)
        if not m or m[1].endswith("D") or m[1] in seen or line.count("(") != line.count(")"): continue
        f = [float(x) for x in re.findall(r"\b(\d{2,3}\.\d{3,5})\b", re.sub(r"\([^)]*\)|156\.7|136\.5", " ", m[2]))]
        if len(f) < 2: continue
        seen.add(m[1]); rx, tx = f[:2]; b = m[1][0]
        what = "Public safety interoperability channel" if not m[1].startswith("MED") else "Medical/EMS channel"
        add(rx, "Public Safety", "P25" if b == "7" else "FM" if b == "L" else "NFM", m[1].replace("–", "-"), what + " (NIFOG)", tx if tx != rx else None,
            ("136.5" if re.search(r"VTAC3", m[1]) else "156.7") if b in "VU8L" else "")
    for n, f, t in [("VSAR16", 155.16, "127.3"), ("VFIRE21", 154.28, "156.7"), ("VFIRE22", 154.265, "156.7"), ("VFIRE23", 154.295, "156.7"), ("VFIRE24", 154.2725, "156.7"),
                    ("VFIRE25", 154.2875, "156.7"), ("VFIRE26", 154.3025, "156.7"), ("VMED28", 155.34, "156.7"), ("VMED29", 155.3475, "156.7"), ("VLAW31", 155.475, "156.7"), ("VLAW32", 155.4825, "156.7")]:
        add(f, "Public Safety", "NFM", n, "Public safety interoperability channel (NIFOG)", None, t)
    frs = [462.5625 + .025*i for i in range(7)] + [467.5625 + .025*i for i in range(7)] + [462.55 + .025*i for i in range(8)]
    for i, f in enumerate(frs, 1): add(f, "GMRS/FRS", "NFM", f"FRS/GMRS {i}", "Shared FRS/GMRS channel (47 CFR 95)")
    for i in range(8): add(462.55 + .025*i, "GMRS/FRS", "FM", f"GMRS RPT {15+i}", "GMRS repeater output (47 CFR 95)", 467.55 + .025*i)
    for i, f in enumerate([151.82, 151.88, 151.94, 154.57, 154.6], 1): add(f, "CB/MURS", "NFM" if i < 4 else "FM", f"MURS {i}", "Licence-free MURS channel (47 CFR 95)")
    cb = [965, 975, 985, 1005, 1015, 1025, 1035, 1055, 1065, 1075, 1085, 1105, 1115, 1125, 1135, 1155, 1165, 1175, 1185, 1205, 1215, 1225, 1255, 1235, 1245] + [1265 + 10*i for i in range(15)]
    for i, f in enumerate(cb, 1): add(26 + f/1000, "CB/MURS", "AM", f"CB {i}", {9: "CB emergency channel", 19: "CB highway channel"}.get(i, "Citizens Band channel (47 CFR 95)"))
    for i, f in enumerate([162.55, 162.4, 162.475, 162.425, 162.45, 162.5, 162.525], 1): add(f, "NOAA Weather", "NFM", f"WX{i}", "NOAA Weather Radio channel")
    for f, n, d in [(121.5, "GUARD VHF", "Civil aviation emergency"), (243.0, "GUARD UHF", "Military aviation emergency"), (122.9, "MULTICOM", "Airfields without a tower or UNICOM"),
                    (122.75, "AIR-AIR", "Fixed-wing air-to-air"), (123.025, "HELO AIR", "Helicopter air-to-air"), (123.1, "SAR", "Search and rescue")]: add(f, "Aviation", "AM", n, d)
    marine, parser = data / "marine.html", MarineTable()
    parser.feed(marine.read_text("latin-1"))
    parser.close()
    if not parser.rows:
        raise ValueError("No marine VHF channels found in marine.html")
    for channel, tx_text, rx_text, use in parser.rows:
        tx = None if tx_text == "--" or tx_text == rx_text else float(tx_text)
        description = use.replace("U.S.", "US").split(". ")[0].strip(" .")
        add(float(rx_text), "Marine", "FM", channel if channel[0] == "A" else f"Marine {channel}", description, tx)
        if len(description) > 60:
            full = clean(description, 90)
            r = list(out[-1])
            r[2] = full
            r[14] = full
            out[-1] = tuple(r)
    return out


# --- packing: one zlib stream per state, dictionary-coded columns ---------------------------------
def varint(n, b):
    while n > 127: b.append(n & 127 | 128); n >>= 7
    b.append(n)


def zz(n): return n << 1 if n >= 0 else (-n << 1) - 1


def pack(rows, fips):
    idx = {f: i for i, f in enumerate(fips)}
    rows = sorted(rows, key=lambda r: (idx[r[0]], r[1], r[2], r[3], r[6] or 0, r[7] or 0, r[4], r[5], r[8]))
    heads, kids = [], []
    for r in rows:
        if not heads or heads[-1][0] != r[:8]: heads.append([r[:8], 0])
        heads[-1][1] += 1; kids.append(r[8:])
    blocks = []
    def strings(vals):
        c = Counter(v for v in vals); order = [v for v, _ in c.most_common()]
        blocks.append("\n".join(str(v) for v in order).encode()); pos = {v: i for i, v in enumerate(order)}
        b = bytearray(); [varint(pos[v], b) for v in vals]; blocks.append(bytes(b))
    def ints(vals):
        b = bytearray(); [varint(v, b) for v in vals]; blocks.append(bytes(b))
    H = [h[0] for h in heads]
    ints([h[1] for h in heads]); ints([idx[h[0]] for h in H]); ints([h[1] for h in H]); ints([h[4] for h in H])
    strings([h[2] for h in H]); blocks.append("\n".join(h[3] for h in H).encode()); strings([h[5] for h in H])
    # lat/lon in 1e-4 deg, delta-coded; 0 marks "no site"
    for col in (6, 7):
        prev, vals = 0, []
        for h in H:
            if h[col] is None: vals.append(0)
            else: q = round(h[col]*1e4); vals.append(zz(q - prev) + 1); prev = q
        ints(vals)
    freqs = sorted({k[0] for k in kids} | {k[4] for k in kids if k[4]}); fi = {f: i for i, f in enumerate(freqs)}
    ints([b - a for a, b in zip([0] + freqs, freqs)])
    prev, vals, n = 0, [], 0
    for h in heads:
        prev = 0
        for k in kids[n:n+h[1]]: vals.append(zz(fi[k[0]] - prev)); prev = fi[k[0]]
        n += h[1]
    ints(vals); strings([k[1] for k in kids]); strings(["" if k[2] is None else f"{k[2]:g}" for k in kids])
    ints([0 if k[3] is None else zz(k[3]) + 1 for k in kids]); ints([0 if k[4] is None else fi[k[4]] + 1 for k in kids])
    strings([k[5] for k in kids]); strings([k[6] for k in kids])
    raw = struct.pack("<II", len(heads), len(kids)) + b"".join(struct.pack("<I", len(b)) + b for b in blocks)
    return zlib.compress(raw, 9)


def main():
    a = argparse.ArgumentParser(); a.add_argument("--data", type=Path, required=True); a.add_argument("--out", type=Path, required=True)
    a.add_argument("--elevation-cache", type=Path, default=None, help="Cache dir for USGS 3DEP .z16 overview tiles")
    a.add_argument("--skip-haat", action="store_true", help="Skip USGS 3DEP HAAT computation")
    a = a.parse_args(); C = Counties(a.data); stats = Counter(); rows = []
    for fn in (uls, broadcast, noaa, airports, ham): rows += fn(a.data, C, stats)
    rows += national(a.data)
    if not a.skip_haat:
        from usgs_haat import enrich_rows_with_usgs_haat
        cache_dir = a.elevation_cache or (a.data / "usgs-3dep-cache")
        rows, haat_summary = enrich_rows_with_usgs_haat(rows, SOURCES, cache_dir)
        stats["info: USGS 3DEP HAAT rows updated"] = haat_summary["updated_rows"]
    by = defaultdict(list)
    for r in rows: by["US" if r[0] == "00000" else C.info[r[0]]["state"]].append(r)
    cat = dict(version=a.data.joinpath("VERSION").read_text().strip(), services=SERVICES, sources=SOURCES, states=[], national=len(by["US"]))
    a.out.mkdir(parents=True, exist_ok=True); total = 0
    cc = Counter(r[0] for r in rows)
    for st in ["US", *sorted(STATES, key=STATES.get)]:
        fips = ["00000"] if st == "US" else sorted((f for f, i in C.info.items() if i["state"] == st), key=lambda f: C.info[f]["name"])
        z = pack(by[st], fips); (a.out / f"{st}.bin").write_bytes(z); total += len(z)
        if st == "US": continue
        cat["states"].append(dict(code=st, name=STATES[st], fips=fips[0][:2], count=len(by[st]), bytes=len(z),
            counties=[[f, C.info[f]["name"], round(C.info[f]["lat"], 4), round(C.info[f]["lon"], 4), *C.info[f]["box"], cc[f]] for f in fips]))
    svc, src = Counter(), Counter()
    for r in rows: svc[SERVICES[r[1]]] += 1; src[SOURCES[r[4]]] += 1
    cat["totals"] = dict(records=len(rows), by_service=dict(svc.most_common()), by_source=dict(src.most_common()))
    (a.out / "catalog.json").write_text(json.dumps(cat, separators=(",", ":"), ensure_ascii=False))
    allc = [c for s in cat["states"] for c in s["counties"]]
    print(json.dumps(dict(states=len(cat["states"]), counties=len(allc), pa=len(next(s for s in cat["states"] if s["code"] == "PA")["counties"]),
        empty=[c[1] for c in allc if c[8] == 0], fewest=sorted((c[8], c[1], c[0]) for c in allc)[:8], packed_bytes=total, totals=cat["totals"], national=len(by["US"]), notes=stats), indent=1))


if __name__ == "__main__":
    main()
