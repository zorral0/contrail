#!/usr/bin/env python3
"""Fetches real airport runway polygons from OurAirports (public domain) for all large airports
globally, plus terminal footprints and simplified taxiways from OpenStreetMap API v0.6 (ODbL)
for 18 key hubs, and emits Sources/FlightCore/BundledAirportLayouts.swift.
"""
import csv, io, json, math, os, re, time, urllib.error, urllib.request

HUBS = {
    "YYZ": (43.677, -79.631),
    "YVR": (49.195, -123.184),
    "YUL": (45.470, -73.741),
    "YHZ": (44.881, -63.509),
    "SFO": (37.619, -122.375),
    "LAX": (33.942, -118.408),
    "JFK": (40.640, -73.779),
    "ORD": (41.979, -87.905),
    "MIA": (25.793, -80.291),
    "DEN": (39.862, -104.673),
    "LHR": (51.471, -0.462),
    "CDG": (49.013, 2.550),
    "FRA": (50.033, 8.571),
    "BCN": (41.297, 2.078),
    "HND": (35.552, 139.780),
    "NRT": (35.765, 140.386),
    "KEF": (63.985, -22.606),
    "AMS": (52.309, 4.764),
}

UA = "Contrail/0.1 (personal flight tracker)"
OURAIRPORTS_AIRPORTS = "https://davidmegginson.github.io/ourairports-data/airports.csv"
OURAIRPORTS_RUNWAYS = "https://davidmegginson.github.io/ourairports-data/runways.csv"

def dist_m(a, b):
    lat = math.radians((a[0] + b[0]) / 2)
    dx = (b[1] - a[1]) * 111320 * math.cos(lat)
    dy = (b[0] - a[0]) * 111132
    return math.hypot(dx, dy)

def poly_len(pts):
    return sum(dist_m(pts[i], pts[i + 1]) for i in range(len(pts) - 1))

def simplify_ring(pts, max_pts=40):
    if len(pts) <= max_pts:
        return [[round(p[0], 5), round(p[1], 5)] for p in pts]
    step = max(2, math.ceil(len(pts) / max_pts))
    out = [pts[i] for i in range(0, len(pts), step)]
    if out[-1] != pts[-1]:
        out.append(pts[-1])
    return [[round(p[0], 5), round(p[1], 5)] for p in out]

def shorten_label(raw):
    if not raw:
        return None
    s = raw.strip()
    m = re.match(r"(?i)^terminal\s+([0-9]+[a-z]?)$", s)
    if m:
        return f"T{m.group(1).upper()}"
    for pat, rep in [
        (r"(?i)^north\s+terminal$", "North"),
        (r"(?i)^south\s+terminal$", "South"),
        (r"(?i)^east\s+terminal$", "East"),
        (r"(?i)^west\s+terminal$", "West"),
        (r"(?i)^international\s+terminal$", "Intl"),
        (r"(?i)^domestic\s+terminal$", "Dom"),
        (r"(?i)^main\s+terminal$", "Main"),
        (r"(?i)^concourse\s+([a-z0-9]+)$", r"C\1"),
    ]:
        if re.match(pat, s):
            return re.sub(pat, rep, s)
    return s if len(s) <= 14 else None

def stitch_rings(segments):
    rem = list(segments)
    rings = []
    while rem:
        cur = list(rem.pop(0))
        while True:
            if len(cur) >= 4 and dist_m(cur[0], cur[-1]) < 15:
                break
            hit = None
            for i, seg in enumerate(rem):
                if dist_m(cur[-1], seg[0]) < 15:
                    hit = (i, False); break
                if dist_m(cur[-1], seg[-1]) < 15:
                    hit = (i, True); break
            if hit is None:
                break
            seg = list(rem.pop(hit[0]))
            if hit[1]:
                seg.reverse()
            cur.extend(seg[1:])
        if len(cur) >= 4:
            rings.append(cur)
    return rings

def get_text(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8")

def fetch_ourairports_runways():
    print("Downloading OurAirports airports.csv and runways.csv...", flush=True)
    airports_csv = get_text(OURAIRPORTS_AIRPORTS, timeout=30)
    runways_csv = get_text(OURAIRPORTS_RUNWAYS, timeout=30)

    ident_to_iata = {}
    for r in csv.DictReader(io.StringIO(airports_csv)):
        iata = (r.get("iata_code") or "").strip().upper()
        if not re.fullmatch(r"[A-Z]{3}", iata):
            continue
        if r.get("type") == "large_airport" or iata in HUBS:
            ident_to_iata[r["ident"]] = iata

    by_iata = {}
    for r in csv.DictReader(io.StringIO(runways_csv)):
        if r.get("closed") == "1":
            continue
        iata = ident_to_iata.get(r.get("airport_ident", ""))
        if not iata:
            continue
        try:
            le_lat = float(r["le_latitude_deg"])
            le_lon = float(r["le_longitude_deg"])
            he_lat = float(r["he_latitude_deg"])
            he_lon = float(r["he_longitude_deg"])
        except (ValueError, TypeError):
            continue
        if dist_m((le_lat, le_lon), (he_lat, he_lon)) < 400:
            continue
        try:
            width_ft = float(r.get("width_ft") or 150)
            width_m = round(max(15.0, min(120.0, width_ft * 0.3048)), 1)
        except ValueError:
            width_m = 45.0
        le_id = (r.get("le_ident") or "").strip()
        he_id = (r.get("he_ident") or "").strip()
        ref = f"{le_id}/{he_id}" if le_id and he_id else (le_id or he_id)
        by_iata.setdefault(iata, []).append({
            "r": ref,
            "w": width_m,
            "p": [[round(le_lat, 5), round(le_lon, 5)], [round(he_lat, 5), round(he_lon, 5)]],
        })
    print(f"Loaded runways for {len(by_iata)} large airports & hubs.", flush=True)
    return by_iata

def fetch_osm_terminals(code, lat, lon):
    for dlat in (0.015, 0.009):
        dlon = dlat / max(0.25, math.cos(math.radians(lat)))
        bbox = f"{lon-dlon:.4f},{lat-dlat:.4f},{lon+dlon:.4f},{lat+dlat:.4f}"
        url = f"https://api.openstreetmap.org/api/0.6/map.json?bbox={bbox}"
        try:
            text = get_text(url, timeout=25)
            osm = json.loads(text)
            return parse_osm_terminals(osm)
        except urllib.error.HTTPError as e:
            if e.code == 400 and dlat > 0.01:
                continue
            raise
    return [], [], []

def parse_osm_terminals(osm):
    nodes = {el["id"]: (el["lat"], el["lon"]) for el in osm.get("elements", []) if el.get("type") == "node" and "lat" in el}
    ways = [el for el in osm.get("elements", []) if el.get("type") == "way"]
    rels = [el for el in osm.get("elements", []) if el.get("type") == "relation"]
    wpts = {w["id"]: [nodes[n] for n in w.get("nodes", []) if n in nodes] for w in ways}
    runways, terminals, taxiways = [], [], []
    for w in ways:
        tags = w.get("tags", {})
        pts = wpts.get(w["id"], [])
        if len(pts) < 2:
            continue
        kind = tags.get("aeroway")
        if kind == "runway" and poly_len(pts) >= 400:
            runways.append({"r": tags.get("ref", ""), "w": 45.0, "p": simplify_ring(pts, 12)})
        elif kind == "terminal" and len(pts) >= 4 and dist_m(pts[0], pts[-1]) < 25:
            name = tags.get("name") or tags.get("ref")
            terminals.append({"n": name, "s": shorten_label(name), "p": simplify_ring(pts, 36)})
        elif kind == "taxiway" and len(taxiways) < 60 and poly_len(pts) >= 80:
            taxiways.append(simplify_ring(pts, 10))
    for rel in rels:
        tags = rel.get("tags", {})
        if tags.get("aeroway") != "terminal" or tags.get("type") != "multipolygon":
            continue
        segs = [wpts[m["ref"]] for m in rel.get("members", []) if m.get("type") == "way" and m.get("role", "") in ("outer", "") and m["ref"] in wpts and len(wpts[m["ref"]]) >= 2]
        for ring in stitch_rings(segs):
            name = tags.get("name") or tags.get("ref")
            terminals.append({"n": name, "s": shorten_label(name), "p": simplify_ring(ring, 40)})
    return runways, terminals, taxiways

def main():
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    out_path = os.path.join(root, "Sources/FlightCore/BundledAirportLayouts.swift")
    cache_path = os.path.join(root, "build/hub-layouts-cache.json")
    os.makedirs(os.path.dirname(cache_path), exist_ok=True)
    osm_cache = json.load(open(cache_path)) if os.path.exists(cache_path) else {}

    all_runways = fetch_ourairports_runways()
    layouts = {}

    for code, rwys in sorted(all_runways.items()):
        layouts[code] = {"r": rwys, "t": [], "x": []}

    for code, (lat, lon) in HUBS.items():
        if code in osm_cache and osm_cache[code].get("t"):
            cached = osm_cache[code]
            rwys = all_runways.get(code) or cached.get("r", [])
            layouts[code] = {"r": rwys, "t": cached["t"], "x": cached.get("x", [])[:60]}
            print(f"{code}: CACHED ({len(rwys)} runways, {len(cached['t'])} terminals, {len(layouts[code]['x'])} taxiways)", flush=True)
            continue
        try:
            osm_rwys, terms, taxis = fetch_osm_terminals(code, lat, lon)
            rwys = all_runways.get(code) or osm_rwys
            layouts[code] = {"r": rwys, "t": terms, "x": taxis}
            osm_cache[code] = {"r": osm_rwys, "t": terms, "x": taxis}
            json.dump(osm_cache, open(cache_path, "w"))
            print(f"{code}: {len(rwys)} runways, {len(terms)} terminals, {len(taxis)} taxiways", flush=True)
        except Exception as e:
            print(f"{code}: OSM FAILED ({e}); keeping {len(all_runways.get(code, []))} runways", flush=True)
        time.sleep(0.6)

    raw = json.dumps(layouts, separators=(",", ":"))
    swift = f'''// Generated by tools/fetch_airport_layouts.py.
// Runways: OurAirports (public domain).
// Terminal footprints & taxiways: © OpenStreetMap contributors (ODbL).
import Foundation

enum BundledAirportLayouts {{
    private struct Compact: Decodable {{
        struct R: Decodable {{ let r: String; let w: Double; let p: [[Double]] }}
        struct T: Decodable {{ let n: String?; let s: String?; let p: [[Double]] }}
        let r: [R]
        let t: [T]
        let x: [[[Double]]]
    }}

    static let all: [String: AirportLayout] = {{
        guard let raw = try? JSONDecoder().decode([String: Compact].self, from: Data(json.utf8)) else {{ return [:] }}
        var out: [String: AirportLayout] = [:]
        out.reserveCapacity(raw.count)
        for (code, c) in raw {{
            let runways = c.r.map {{ AirportLayout.Runway(ref: $0.r, widthMeters: $0.w, points: $0.p.map {{ GeoPoint(latitude: $0[0], longitude: $0[1]) }}) }}
            let terminals = c.t.map {{ AirportLayout.Terminal(name: $0.n, shortLabel: $0.s, ring: $0.p.map {{ GeoPoint(latitude: $0[0], longitude: $0[1]) }}) }}
            let taxiways = c.x.map {{ $0.map {{ GeoPoint(latitude: $0[0], longitude: $0[1]) }} }}
            out[code] = AirportLayout(code: code, runways: runways, terminals: terminals, taxiways: taxiways)
        }}
        return out
    }}()

    private static let json = #"""
{raw}
"""#
}}
'''
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(swift)
    hubs_with_terms = sum(1 for c in HUBS if layouts.get(c, {}).get("t"))
    print(f"Wrote {len(layouts)} airport layouts ({hubs_with_terms}/{len(HUBS)} hubs with terminals, {len(raw)} bytes JSON) to {out_path}")

if __name__ == "__main__":
    main()
