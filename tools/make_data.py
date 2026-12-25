"""Turns the downloaded airport list and coastline into Swift files.

Usage: python3 -I tools/make_data.py airports.csv land.geojson
Sources: OurAirports (public domain) and Natural Earth 1:110m land (public domain).
Time zones aren't in the airport list. They come from the nearest zone city in the same country,
with explicit rules where the US, Canada and Australia are split by state or province.
"""
import csv, json, math, pathlib, re, sys

OUT = pathlib.Path(__file__).resolve().parent.parent / "Sources/FlightCore"
zones = {}
for line in open("/usr/share/zoneinfo/zone.tab", encoding="utf-8"):
    if line.startswith("#"): continue
    cc, pos, tz = line.rstrip("\n").split("\t")[:3]
    def deg(s):
        d = s[1:]; n = 2 if len(d) in (4, 6) else 3
        return (1 if s[0] == "+" else -1) * (int(d[:n]) + int(d[n:n + 2]) / 60 + (int(d[n + 2:]) / 3600 if len(d) > n + 2 else 0))
    a, b = re.match(r"([+-]\d+)([+-]\d+)", pos).groups()
    zones.setdefault(cc, []).append((deg(a), deg(b), tz))

A = "America/"
US = dict.fromkeys("CT DE DC GA ME MD MA NH NJ NY NC OH PA RI SC VT VA WV".split(), A + "New_York")
US |= dict.fromkeys("AL AR IL IA LA MN MS MO OK WI".split(), A + "Chicago") | dict.fromkeys("CO MT NM UT WY".split(), A + "Denver")
US |= dict.fromkeys("CA NV WA".split(), A + "Los_Angeles") | {"AZ": A + "Phoenix", "HI": "Pacific/Honolulu"}
CA = dict(AB="Edmonton", SK="Regina", MB="Winnipeg", NB="Halifax", NS="Halifax", PE="Halifax", YT="Whitehorse", NT="Yellowknife")
AU = dict(QLD="Brisbane", VIC="Melbourne", SA="Adelaide", WA="Perth", NT="Darwin", TAS="Hobart", ACT="Sydney")

def zone(cc, region, la, lo):
    s = region.split("-")[-1]
    if cc == "US":
        if s in US: return US[s]
        split = {  # state: (second zone applies?, second zone, main zone)
            "FL": (lo < -85.0, "Chicago", "New_York"), "TN": (lo < -85.4, "Chicago", "New_York"), "KY": (lo < -86.2, "Chicago", "New_York"),
            "IN": (lo < -86.8 and not 38.6 < la < 41, "Chicago", "Indiana/Indianapolis"), "MI": (lo < -87.5 and la > 45, "Chicago", "Detroit"),
            "TX": (lo < -104.5, "Denver", "Chicago"), "KS": (lo < -101.4, "Denver", "Chicago"), "NE": (lo < -101, "Denver", "Chicago"),
            "SD": (lo < -100.6, "Denver", "Chicago"), "ND": (lo < -101.5 and la < 47.5, "Denver", "Chicago"), "ID": (la > 45.5, "Los_Angeles", "Boise"),
            "OR": (lo > -117.3 and la < 44.5, "Boise", "Los_Angeles"), "AK": (lo < -169.5 and la < 54, "Adak", "Anchorage"),
        }
        if s in split: t = split[s]; return A + (t[1] if t[0] else t[2])
    if cc == "CA":
        if s in CA: return A + CA[s]
        if s == "BC": return A + ("Dawson_Creek" if lo > -121.9 and la > 55.5 else "Edmonton" if lo > -117 and la < 51.5 else "Vancouver")
        if s == "ON": return A + ("Winnipeg" if lo < -90 else "Toronto")
        if s == "QC": return A + ("Halifax" if lo > -63 and la < 48 else "Puerto_Rico" if lo > -59 else "Toronto")
        if s == "NL": return A + ("Goose_Bay" if la > 52 and lo < -56 else "St_Johns")
        if s == "NU": return A + ("Iqaluit" if lo > -85 else "Rankin_Inlet" if lo > -102 else "Cambridge_Bay")
    if cc == "AU":
        if s in AU: return "Australia/" + AU[s]
        if s == "NSW" and lo > 141.7: return "Australia/Sydney"
    if cc == "CN": return "Asia/Shanghai"
    near = zones.get(cc) or [z for v in zones.values() for z in v]
    c = math.cos(math.radians(la))
    return min(near, key=lambda z: (z[0] - la) ** 2 + (((z[1] - lo + 180) % 360 - 180) * c) ** 2)[2]

rows = []
for r in csv.DictReader(open(sys.argv[1], encoding="utf-8")):
    code = r["iata_code"]
    if not re.fullmatch("[A-Z]{3}", code) or not (r["scheduled_service"] == "yes" or r["type"] in ("large_airport", "medium_airport")): continue
    la, lo = float(r["latitude_deg"]), float(r["longitude_deg"])
    name = re.sub(r" (International )?(Airport|Airfield|Aerodrome)$", lambda m: " Intl" if m[1] else "", r["name"])
    city = re.sub(r"\s*\(.*", "", r["municipality"]).strip() or name
    rank = 2 * (r["type"] == "large_airport") + (r["scheduled_service"] == "yes")
    clean = lambda s: re.sub(r'[|\n\r"\\#]', " ", s).strip()
    rows.append((code, clean(name), clean(city), r["iso_country"], f"{la:.3f}", f"{lo:.3f}", zone(r["iso_country"], r["iso_region"], la, lo), str(rank)))
rows.sort()
(OUT / "AirportData.swift").write_text('// Made by tools/make_data.py from OurAirports (public domain). Don\'t edit by hand.\nenum AirportData {\n    static let rows = #"""\n' + "\n".join("|".join(r) for r in rows) + '\n"""#\n}\n', encoding="utf-8")

rings = []
for f in json.load(open(sys.argv[2]))["features"]:
    g = f["geometry"]
    for poly in [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]:
        rings.append(" ".join(f"{x:.1f},{y:.1f}" for x, y in poly[0]))
(OUT / "CoastData.swift").write_text('// Made by tools/make_data.py from Natural Earth (public domain). Don\'t edit by hand.\nenum CoastData {\n    static let rings = #"""\n' + "\n".join(rings) + '\n"""#\n}\n')
print(len(rows), "airports,", len(rings), "land shapes")
