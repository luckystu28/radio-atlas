"""Pull active land-mobile, aviation and marine licences out of FCC ULS weekly dumps."""
import csv, pickle, re, sys
from collections import defaultdict
from pathlib import Path

PS = set("PW YW GE GF GP YE YF YP SG SL SY".split())
BIZ = set("IG YG GB GI GJ GO GU YB YI YJ YO YU".split())
AIR = {"AF", "AA", "AR"}
SEA = {"MC", "MK"}

def rows(path):
    with open(path, encoding="latin-1", newline="\n") as f:
        for line in f:
            yield line.rstrip("\r\n").split("|")

def num(v):
    try: return float(v)
    except ValueError: return None

def dms(p, i):
    d, m, s, h = p[i:i+4]
    if not d: return None
    v = float(d) + float(m or 0)/60 + float(s or 0)/3600
    return round(-v if h in ("S", "W") else v, 5)

def group(code):
    return "Public Safety" if code in PS else "Business/Industrial" if code in BIZ else "Aviation" if code in AIR else "Marine" if code in SEA else None

def extract(d):
    d = Path(d); lic = {}
    for p in rows(d/"HD.dat"):
        if len(p) > 6 and p[0] == "HD" and p[5] == "A" and group(p[6]): lic[p[1]] = [p[4], p[6], ""]
    for p in rows(d/"EN.dat"):
        if len(p) > 10 and p[0] == "EN" and p[5] == "L" and p[1] in lic:
            lic[p[1]][2] = (p[7] or " ".join(x for x in (p[8], p[10]) if x)).strip()
    loc = {}
    for p in rows(d/"LO.dat"):
        if len(p) > 26 and p[0] == "LO" and p[1] in lic:
            try: loc[p[1], p[8]] = (p[6], p[12].strip(), p[13].strip(), p[14].strip(), dms(p, 19), dms(p, 23), p[16], num(p[15]))
            except ValueError: pass
    haat = {}
    for p in rows(d/"AN.dat"):
        if len(p) > 19 and p[0] == "AN" and p[19] and p[1] in lic: haat[p[1], p[7], p[6]] = num(p[19])
    em = {}
    for p in rows(d/"EM.dat"):
        if len(p) > 9 and p[0] == "EM" and p[1] in lic:
            em.setdefault((p[1], p[5], p[6], p[7]), []).append(p[9]) if (p[1],p[5],p[6],p[7]) not in em or len(em[p[1],p[5],p[6],p[7]]) < 4 else None
    out = []
    for p in rows(d/"FR.dat"):
        if len(p) < 17 or p[0] != "FR" or p[1] not in lic or not p[10] or p[11]: continue
        l = loc.get((p[1], p[6]))
        if not l: continue
        call, code, name = lic[p[1]]
        out.append((p[1], call, code, name, p[8], l, round(float(p[10])*1e6), num(p[16]), num(p[15]), haat.get((p[1], p[6], p[7])), tuple(em.get((p[1], p[6], p[7], p[10]), ())), p[13+0] if False else ""))
    return out

if __name__ == "__main__":
    out = extract(sys.argv[1]); pickle.dump(out, open(sys.argv[2], "wb")); print(len(out))
