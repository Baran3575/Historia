#!/usr/bin/env python3
"""
Generate world_provinces.json from Natural Earth 50m states (for large nations)
and 110m countries (for all other nations), with simplified polygons, centroids,
terrain classification, and automatic land + strait adjacency.
"""
import json
import math
import os
from collections import defaultdict

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE_DIR = os.path.join(BASE_DIR, ".cache", "ne_raw")
OUT_PATH = os.path.join(BASE_DIR, "assets", "map", "world_provinces.json")

# Map projection dimensions: Equirectangular [lon -180..180] -> [0..2000], [lat 84..-58] -> [0..1000]
MAP_W = 2000.0
MAP_H = 1000.0
LAT_MAX = 84.0
LAT_MIN = -58.0

# Countries whose admin-1 provinces we take from states_50m.geojson
ADMIN1_COUNTRIES = {
    "Russia",
    "United States of America",
    "China",
    "India",
    "Brazil",
    "Canada",
    "Australia",
    "Indonesia",
    "South Africa",
}

ADMIN1_ISO_MAP = {
    "Russia": "RUS",
    "United States of America": "USA",
    "China": "CHN",
    "India": "IND",
    "Brazil": "BRA",
    "Canada": "CAN",
    "Australia": "AUS",
    "Indonesia": "IDN",
    "South Africa": "ZAF",
}


def project(lon: float, lat: float):
    lat = max(LAT_MIN, min(LAT_MAX, lat))
    x = (lon + 180.0) / 360.0 * MAP_W
    y = (LAT_MAX - lat) / (LAT_MAX - LAT_MIN) * MAP_H
    return round(x, 1), round(y, 1)


def point_line_dist(pt, start, end):
    if start == end:
        return math.hypot(pt[0] - start[0], pt[1] - start[1])
    dx = end[0] - start[0]
    dy = end[1] - start[1]
    t = ((pt[0] - start[0]) * dx + (pt[1] - start[1]) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    proj_x = start[0] + t * dx
    proj_y = start[1] + t * dy
    return math.hypot(pt[0] - proj_x, pt[1] - proj_y)


def douglas_peucker(pts, eps):
    if len(pts) <= 3:
        return pts
    dmax = 0.0
    index = 0
    end = len(pts) - 1
    for i in range(1, end):
        d = point_line_dist(pts[i], pts[0], pts[end])
        if d > dmax:
            index = i
            dmax = d
    if dmax > eps:
        left = douglas_peucker(pts[: index + 1], eps)
        right = douglas_peucker(pts[index:], eps)
        return left[:-1] + right
    else:
        return [pts[0], pts[end]]


def polygon_area(ring):
    area = 0.0
    n = len(ring)
    for i in range(n):
        j = (i + 1) % n
        area += ring[i][0] * ring[j][1]
        area -= ring[j][0] * ring[i][1]
    return abs(area) / 2.0


def polygon_centroid(ring):
    if not ring:
        return (0.0, 0.0)
    cx = sum(p[0] for p in ring) / len(ring)
    cy = sum(p[1] for p in ring) / len(ring)
    return (round(cx, 1), round(cy, 1))


def extract_rings(geom):
    gtype = geom.get("type")
    coords = geom.get("coordinates", [])
    raw_rings = []
    if gtype == "Polygon":
        if coords:
            raw_rings.append(coords[0])
    elif gtype == "MultiPolygon":
        for poly in coords:
            if poly:
                raw_rings.append(poly[0])
    rings = []
    for r in raw_rings:
        # Filter out Antarctica points if any
        proj = [project(pt[0], pt[1]) for pt in r]
        # Remove consecutive duplicates
        dedup = []
        for p in proj:
            if not dedup or p != dedup[-1]:
                dedup.append(p)
        if len(dedup) < 4:
            continue
        simp = douglas_peucker(dedup, 0.65)
        if len(simp) >= 4 and polygon_area(simp) >= 3.5:
            rings.append(simp)
    return rings


def classify_terrain(name: str, iso: str, lon: float, lat: float) -> str:
    n_low = name.lower()
    if any(k in n_low for k in ["tokyo", "beijing", "shanghai", "london", "paris", "new york", "moscow", "istanbul", "berlin", "delhi", "seoul", "singapore"]):
        return "urban"
    if abs(lat) > 62 or any(k in n_low for k in ["siberia", "yakut", "chukot", "yamal", "nunavut", "yukon", "greenland", "iceland", "alaska", "magadan", "murmansk", "kamchatka"]):
        return "tundra"
    if (14 <= lat <= 33 and -17 <= lon <= 60) or any(k in n_low for k in ["sahara", "arabia", "saudi", "oman", "yemen", "libya", "egypt", "algeria", "mauritania", "mali", "niger", "chad", "sudan", "iraq", "jordan", "xinjiang", "gobi", "nevada", "arizona", "western australia"]):
        return "desert"
    if (-12 <= lat <= 12 and (-78 <= lon <= -48 or 9 <= lon <= 32 or 95 <= lon <= 150)) or any(k in n_low for k in ["amazon", "congo", "papua", "kalimantan", "sumatra", "java", "borneo", "vietnam", "myanmar", "cambodia", "laos", "malaysia"]):
        return "jungle"
    if any(k in n_low for k in ["tibet", "xizang", "qinghai", "sichuan", "yunnan", "nepal", "bhutan", "switzerland", "austria", "afghanistan", "tajikistan", "kyrgyzstan", "armenia", "georgia", "peru", "bolivia", "chile", "colorado", "montana", "wyoming", "kashmir", "himachal", "uttarakhand", "dagestan", "chechnya", "norway", "iran"]):
        return "mountains"
    if any(k in n_low for k in ["poland", "belarus", "ukraine", "hungary", "netherlands", "denmark", "england", "france", "germany", "texas", "kansas", "iowa", "illinois", "pampas", "argentina", "kazakhstan"]):
        return "plains"
    if abs(lat) > 45:
        return "forest"
    return "hills" if (abs(lon) % 7 < 2.2) else "plains"


def main():
    with open(os.path.join(CACHE_DIR, "countries_110m.geojson"), encoding="utf-8") as f:
        countries_geo = json.load(f)
    with open(os.path.join(CACHE_DIR, "states_50m.geojson"), encoding="utf-8") as f:
        states_geo = json.load(f)

    provinces = []

    # 1. Add admin-1 states for major countries
    for feat in states_geo["features"]:
        props = feat["properties"]
        admin = props.get("admin", "")
        if admin not in ADMIN1_COUNTRIES:
            continue
        name = props.get("name") or props.get("name_en") or "Region"
        iso = ADMIN1_ISO_MAP[admin]
        rings = extract_rings(feat["geometry"])
        if not rings:
            continue
        lon = float(props.get("longitude") or 0.0)
        lat = float(props.get("latitude") or 0.0)
        if lon == 0.0 and lat == 0.0:
            # fallback from centroid
            cx, cy = polygon_centroid(rings[0])
            lon = cx / MAP_W * 360.0 - 180.0
            lat = LAT_MAX - cy / MAP_H * (LAT_MAX - LAT_MIN)
        total_area = sum(polygon_area(r) for r in rings)
        largest = max(rings, key=polygon_area)
        cx, cy = polygon_centroid(largest)
        provinces.append({
            "name": name,
            "iso": iso,
            "countryName": admin,
            "lon": round(lon, 2),
            "lat": round(lat, 2),
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(name, iso, lon, lat),
            "rings": rings,
        })

    # 2. Add admin-0 countries for all other countries (excluding Antarctica)
    for feat in countries_geo["features"]:
        props = feat["properties"]
        admin = props.get("ADMIN") or props.get("NAME") or "Country"
        if admin == "Antarctica" or admin in ADMIN1_COUNTRIES:
            continue
        iso = props.get("ISO_A3") or props.get("ADM0_A3") or "UNK"
        if iso == "-99":
            iso = props.get("ADM0_A3") or "UNK"
        rings = extract_rings(feat["geometry"])
        if not rings:
            continue
        total_area = sum(polygon_area(r) for r in rings)
        largest = max(rings, key=polygon_area)
        cx, cy = polygon_centroid(largest)
        lon = cx / MAP_W * 360.0 - 180.0
        lat = LAT_MAX - cy / MAP_H * (LAT_MAX - LAT_MIN)
        provinces.append({
            "name": props.get("NAME") or admin,
            "iso": iso,
            "countryName": admin,
            "lon": round(lon, 2),
            "lat": round(lat, 2),
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(admin, iso, lon, lat),
            "rings": rings,
        })

    # Assign IDs and bounding boxes
    bboxes = []
    for idx, p in enumerate(provinces):
        p["id"] = idx
        xs = [pt[0] for r in p["rings"] for pt in r]
        ys = [pt[1] for r in p["rings"] for pt in r]
        bboxes.append((min(xs), min(ys), max(xs), max(ys)))

    # Compute land neighbors via bbox overlap + vertex proximity
    neighbors = defaultdict(set)
    n = len(provinces)
    PAD = 3.2  # ~0.58 deg proximity threshold
    for i in range(n):
        ax0, ay0, ax1, ay1 = bboxes[i]
        pts_i = [pt for r in provinces[i]["rings"] for pt in r]
        for j in range(i + 1, n):
            bx0, by0, bx1, by1 = bboxes[j]
            if ax1 + PAD < bx0 or bx1 + PAD < ax0 or ay1 + PAD < by0 or by1 + PAD < ay0:
                continue
            pts_j = [pt for r in provinces[j]["rings"] for pt in r]
            # Check proximity
            found = False
            for px, py in pts_i:
                for qx, qy in pts_j:
                    if abs(px - qx) <= PAD and abs(py - qy) <= PAD:
                        if math.hypot(px - qx, py - qy) <= PAD:
                            found = True
                            break
                if found:
                    break
            if found:
                neighbors[i].add(j)
                neighbors[j].add(i)

    # Add strategic strait / sea crossings so island nations aren't isolated
    def find_by_name_or_iso(query):
        q = query.lower()
        for p in provinces:
            if p["name"].lower() == q or p["iso"].lower() == q:
                return p["id"]
        for p in provinces:
            if q in p["name"].lower():
                return p["id"]
        return None

    sea_pairs = [
        ("GBR", "FRA"), ("GBR", "IRL"), ("GBR", "NOR"),
        ("ESP", "MAR"), ("ITA", "TUN"), ("GRC", "TUR"),
        ("DNK", "SWE"), ("SWE", "FIN"), ("EST", "FIN"),
        ("JPN", "KOR"), ("JPN", "TWN"), ("TWN", "Fujian"),
        ("PHL", "TWN"), ("PHL", "Sabah"), ("IDN", "MYS"),
        ("SGP", "MYS"), ("Sumatra", "MYS"), ("Java", "Sumatra"),
        ("Kalimantan", "Sulawesi"), ("Sulawesi", "Papua"),
        ("Papua", "Queensland"), ("AUS", "NZL"), ("Tasmania", "Victoria"),
        ("CUB", "Florida"), ("CUB", "MEX"), ("CUB", "HTI"),
        ("DOM", "PRI"), ("LKA", "Tamil Nadu"), ("MDG", "MOZ"),
        ("ISL", "GBR"), ("ISL", "GRL"), ("GRL", "Nunavut"),
        ("Alaska", "Chukotka"), ("Sakhalin", "JPN"), ("Hainan", "Guangdong"),
    ]
    sea_neighbors = defaultdict(set)
    for a, b in sea_pairs:
        ia = find_by_name_or_iso(a)
        ib = find_by_name_or_iso(b)
        if ia is not None and ib is not None and ia != ib:
            neighbors[ia].add(ib)
            neighbors[ib].add(ia)
            sea_neighbors[ia].add(ib)
            sea_neighbors[ib].add(ia)

    # Connect any remaining isolated island provinces to their nearest neighbor
    for i in range(n):
        if not neighbors[i]:
            cx, cy = provinces[i]["center"]
            best_j = min(
                (j for j in range(n) if j != i),
                key=lambda j: math.hypot(provinces[j]["center"][0] - cx, provinces[j]["center"][1] - cy),
            )
            neighbors[i].add(best_j)
            neighbors[best_j].add(i)
            sea_neighbors[i].add(best_j)
            sea_neighbors[best_j].add(i)

    # Flatten rings to compact list of [x0, y0, x1, y1, ...] for smaller JSON & faster parsing
    out_provinces = []
    for p in provinces:
        flat_rings = []
        for r in p["rings"]:
            flat = []
            for x, y in r:
                flat.append(x)
                flat.append(y)
            flat_rings.append(flat)
        pid = p["id"]
        out_provinces.append({
            "id": pid,
            "name": p["name"],
            "iso": p["iso"],
            "countryName": p["countryName"],
            "center": p["center"],
            "area": p["area"],
            "terrain": p["terrain"],
            "neighbors": sorted(neighbors[pid]),
            "seaNeighbors": sorted(sea_neighbors[pid]),
            "rings": flat_rings,
        })

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump({
            "width": MAP_W,
            "height": MAP_H,
            "provinces": out_provinces,
        }, f, separators=(",", ":"))

    size_kb = os.path.getsize(OUT_PATH) / 1024.0
    isolated = sum(1 for p in out_provinces if not p["neighbors"])
    print(f"Generated {len(out_provinces)} provinces -> {OUT_PATH} ({size_kb:.1f} KB), isolated={isolated}")


if __name__ == "__main__":
    main()
