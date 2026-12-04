#!/usr/bin/env python3
"""
Generate ~5,000 world provinces from Natural Earth 50m countries and 50m states
using area-weighted Voronoi polygon subdivision and spatial-hash adjacency.
"""
import json
import math
import os
from collections import defaultdict

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE_DIR = os.path.join(BASE_DIR, ".cache", "ne_raw")
OUT_PATH = os.path.join(BASE_DIR, "assets", "map", "world_provinces.json")

MAP_W = 2000.0
MAP_H = 1000.0
LAT_MAX = 84.0
LAT_MIN = -58.0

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

# Target province area in map units^2 (~2000x1000 map) tuned to yield ~5,000 total provinces worldwide.
TARGET_PROVINCE_AREA = 115.0

# Major named cities so key strategic locations always keep their real city names
MAJOR_CITIES = [
    ("Istanbul", 28.98, 41.01, "TUR"), ("Ankara", 32.86, 39.93, "TUR"),
    ("Izmir", 27.14, 38.42, "TUR"), ("Antalya", 30.71, 36.89, "TUR"),
    ("Bursa", 29.06, 40.19, "TUR"), ("Adana", 35.33, 37.00, "TUR"),
    ("Konya", 32.49, 37.87, "TUR"), ("Trabzon", 39.72, 41.00, "TUR"),
    ("Erzurum", 41.27, 39.90, "TUR"), ("Diyarbakir", 40.23, 37.91, "TUR"),
    ("Samsun", 36.33, 41.29, "TUR"), ("Van", 43.38, 38.50, "TUR"),
    ("Gaziantep", 37.38, 37.06, "TUR"), ("Edirne", 26.56, 41.67, "TUR"),
    ("Kayseri", 35.48, 38.73, "TUR"), ("Eskisehir", 30.52, 39.77, "TUR"),
    ("Berlin", 13.40, 52.52, "DEU"), ("Munich", 11.58, 48.14, "DEU"),
    ("Hamburg", 9.99, 53.55, "DEU"), ("Frankfurt", 8.68, 50.11, "DEU"),
    ("Cologne", 6.96, 50.94, "DEU"), ("Stuttgart", 9.18, 48.78, "DEU"),
    ("Paris", 2.35, 48.86, "FRA"), ("Lyon", 4.83, 45.76, "FRA"),
    ("Marseille", 5.37, 43.30, "FRA"), ("Bordeaux", -0.58, 44.84, "FRA"),
    ("London", -0.12, 51.51, "GBR"), ("Manchester", -2.24, 53.48, "GBR"),
    ("Edinburgh", -3.19, 55.95, "GBR"), ("Rome", 12.50, 41.90, "ITA"),
    ("Milan", 9.19, 45.46, "ITA"), ("Naples", 14.27, 40.85, "ITA"),
    ("Madrid", -3.70, 40.42, "ESP"), ("Barcelona", 2.17, 41.39, "ESP"),
    ("Warsaw", 21.01, 52.23, "POL"), ("Krakow", 19.94, 50.06, "POL"),
    ("Kyiv", 30.52, 50.45, "UKR"), ("Kharkiv", 36.23, 49.99, "UKR"),
    ("Odesa", 30.72, 46.48, "UKR"), ("Moscow", 37.62, 55.75, "RUS"),
    ("St. Petersburg", 30.33, 59.93, "RUS"), ("Tokyo", 139.69, 35.69, "JPN"),
    ("Osaka", 135.50, 34.69, "JPN"), ("Seoul", 126.98, 37.57, "KOR"),
    ("Beijing", 116.40, 39.90, "CHN"), ("Shanghai", 121.47, 31.23, "CHN"),
    ("Delhi", 77.21, 28.61, "IND"), ("Mumbai", 72.88, 19.08, "IND"),
    ("Cairo", 31.24, 30.04, "EGY"), ("Tehran", 51.39, 35.69, "IRN"),
    ("Riyadh", 46.68, 24.71, "SAU"), ("Baghdad", 44.36, 33.31, "IRQ"),
    ("New York", -74.00, 40.71, "USA"), ("Washington", -77.03, 38.90, "USA"),
    ("Chicago", -87.63, 41.88, "USA"), ("Los Angeles", -118.24, 34.05, "USA"),
    ("Sao Paulo", -46.63, -23.55, "BRA"), ("Buenos Aires", -58.38, -34.60, "ARG"),
]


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
    return math.hypot(pt[0] - (start[0] + t * dx), pt[1] - (start[1] + t * dy))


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


def point_in_poly(pt, poly):
    x, y = pt
    inside = False
    n = len(poly)
    for i in range(n):
        j = (i - 1) % n
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / ((yj - yi) or 1e-9) + xi):
            inside = not inside
    return inside


def clip_polygon_half_plane(poly, a, b):
    if not poly:
        return []
    mx = (a[0] + b[0]) * 0.5
    my = (a[1] + b[1]) * 0.5
    nx = a[0] - b[0]
    ny = a[1] - b[1]

    def inside(p):
        return (p[0] - mx) * nx + (p[1] - my) * ny >= 0.0

    def intersect(p1, p2):
        dx = p2[0] - p1[0]
        dy = p2[1] - p1[1]
        denom = dx * nx + dy * ny
        if abs(denom) < 1e-9:
            return p1
        t = ((mx - p1[0]) * nx + (my - p1[1]) * ny) / denom
        t = max(0.0, min(1.0, t))
        return (round(p1[0] + t * dx, 1), round(p1[1] + t * dy, 1))

    out = []
    n = len(poly)
    for i in range(n):
        curr = poly[i]
        prev = poly[(i - 1) % n]
        c_in = inside(curr)
        p_in = inside(prev)
        if c_in:
            if not p_in:
                out.append(intersect(prev, curr))
            out.append(curr)
        elif p_in:
            out.append(intersect(prev, curr))
    return out


def extract_rings(geom, simplify_eps=0.45):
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
        proj = [project(pt[0], pt[1]) for pt in r]
        dedup = []
        for p in proj:
            if not dedup or p != dedup[-1]:
                dedup.append(p)
        if len(dedup) < 4:
            continue
        simp = douglas_peucker(dedup, simplify_eps)
        if len(simp) >= 4 and polygon_area(simp) >= 0.45:
            rings.append(simp)
    return rings


def classify_terrain(name: str, lon: float, lat: float, force_urban: bool = False) -> str:
    n_low = name.lower()
    if force_urban:
        return "urban"
    if abs(lat) > 62 or any(k in n_low for k in ["siberia", "yakut", "chukot", "yamal", "nunavut", "yukon", "greenland", "iceland", "alaska", "magadan", "murmansk", "kamchatka"]):
        return "tundra"
    if (14 <= lat <= 33 and -17 <= lon <= 60) or any(k in n_low for k in ["sahara", "arabia", "saudi", "oman", "yemen", "libya", "algeria", "mauritania", "mali", "niger", "chad", "sudan", "jordan", "xinjiang", "gobi", "nevada", "arizona"]):
        return "desert"
    if (-12 <= lat <= 12 and (-78 <= lon <= -48 or 9 <= lon <= 32 or 95 <= lon <= 150)) or any(k in n_low for k in ["amazon", "congo", "papua", "kalimantan", "sumatra", "java", "borneo", "vietnam", "myanmar"]):
        return "jungle"
    if any(k in n_low for k in ["tibet", "xizang", "qinghai", "sichuan", "nepal", "bhutan", "switzerland", "austria", "afghanistan", "armenia", "georgia", "peru", "bolivia", "chile", "colorado", "montana", "erzurum", "van", "trabzon", "norway"]):
        return "mountains"
    if abs(lat) > 45:
        return "forest"
    return "hills" if (abs(lon) % 7 < 2.1) else "plains"


def generate_voronoi_subdivisions(base_name: str, iso: str, country_name: str, rings, city_pts):
    total_area = sum(polygon_area(r) for r in rings)
    # Determine number of provinces for this base region
    # Give Turkey & Europe slightly finer granularity
    eff_target = TARGET_PROVINCE_AREA * (
        0.04 if iso == "TUR" else (0.25 if iso in {"DEU", "FRA", "ITA", "GBR", "ESP", "POL", "UKR", "ROU", "GRC"} else 1.0)
    )
    target_count = max(1, min(81, int(round(total_area / eff_target))))

    if target_count <= 1:
        largest = max(rings, key=polygon_area)
        cx, cy = polygon_centroid(largest)
        lon = cx / MAP_W * 360.0 - 180.0
        lat = LAT_MAX - cy / MAP_H * (LAT_MAX - LAT_MIN)
        is_urb = any(math.hypot(cx - cpt[0], cy - cpt[1]) < 4.5 for _, cpt, _ in city_pts)
        return [{
            "name": base_name,
            "iso": iso,
            "countryName": country_name,
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(base_name, lon, lat, force_urban=is_urb),
            "rings": rings,
        }]

    # Collect interior seeds: first any major cities inside this polygon, then jittered grid seeds
    seeds = []
    for cname, cpt, c_iso in city_pts:
        if c_iso == iso and any(point_in_poly(cpt, r) for r in rings):
            seeds.append((cname, cpt, True))

    xs = [pt[0] for r in rings for pt in r]
    ys = [pt[1] for r in rings for pt in r]
    minx, maxx = min(xs), max(xs)
    miny, maxy = min(ys), max(ys)

    step = math.sqrt(max(0.8, total_area / target_count))
    gx = minx + step * 0.45
    row = 0
    while gx < maxx and len(seeds) < target_count + 15:
        gy = miny + step * (0.35 if row % 2 == 0 else 0.75)
        while gy < maxy:
            pt = (round(gx, 1), round(gy, 1))
            if any(point_in_poly(pt, r) for r in rings):
                # Avoid placing too close to an existing city seed
                if all(math.hypot(pt[0] - s[1][0], pt[1] - s[1][1]) > step * 0.45 for s in seeds):
                    seeds.append((None, pt, False))
            gy += step
        gx += step
        row += 1

    if len(seeds) <= 1:
        largest = max(rings, key=polygon_area)
        cx, cy = polygon_centroid(largest)
        lon = cx / MAP_W * 360.0 - 180.0
        lat = LAT_MAX - cy / MAP_H * (LAT_MAX - LAT_MIN)
        return [{
            "name": base_name,
            "iso": iso,
            "countryName": country_name,
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(base_name, lon, lat),
            "rings": rings,
        }]

    sub_provs = []
    unnamed_idx = 1
    for i, (sname, spt, is_urb) in enumerate(seeds):
        cell_rings = []
        # Only clip against nearby seeds (within 3.5 * step) for speed
        nearby = [j for j, (_, opt, _) in enumerate(seeds) if j != i and math.hypot(spt[0] - opt[0], spt[1] - opt[1]) < step * 4.5]
        if not nearby:
            nearby = [j for j in range(len(seeds)) if j != i]

        for ring in rings:
            poly = ring[:-1] if ring[0] == ring[-1] else list(ring)
            for j in nearby:
                poly = clip_polygon_half_plane(poly, spt, seeds[j][1])
                if len(poly) < 3:
                    break
            if len(poly) >= 3:
                closed = poly + [poly[0]]
                if polygon_area(closed) >= 0.35:
                    cell_rings.append(closed)

        if cell_rings:
            c_area = sum(polygon_area(r) for r in cell_rings)
            largest = max(cell_rings, key=polygon_area)
            cx, cy = polygon_centroid(largest)
            lon = cx / MAP_W * 360.0 - 180.0
            lat = LAT_MAX - cy / MAP_H * (LAT_MAX - LAT_MIN)
            if sname:
                pname = sname
            else:
                pname = f"{base_name} {unnamed_idx}"
                unnamed_idx += 1
            sub_provs.append({
                "name": pname,
                "iso": iso,
                "countryName": country_name,
                "center": [cx, cy],
                "area": round(c_area, 1),
                "terrain": classify_terrain(pname, lon, lat, force_urban=is_urb),
                "rings": cell_rings,
            })

    return sub_provs if sub_provs else [{
        "name": base_name,
        "iso": iso,
        "countryName": country_name,
        "center": polygon_centroid(max(rings, key=polygon_area)),
        "area": round(total_area, 1),
        "terrain": "plains",
        "rings": rings,
    }]


def main():
    with open(os.path.join(CACHE_DIR, "countries_50m.geojson"), encoding="utf-8") as f:
        countries_geo = json.load(f)
    with open(os.path.join(CACHE_DIR, "states_50m.geojson"), encoding="utf-8") as f:
        states_geo = json.load(f)

    city_pts = [(name, project(lon, lat), iso) for (name, lon, lat, iso) in MAJOR_CITIES]
    provinces = []

    for feat in states_geo["features"]:
        props = feat["properties"]
        admin = props.get("admin", "")
        if admin not in ADMIN1_COUNTRIES:
            continue
        name = props.get("name") or props.get("name_en") or "Region"
        iso = ADMIN1_ISO_MAP[admin]
        rings = extract_rings(feat["geometry"], simplify_eps=0.45)
        if not rings:
            continue
        provinces.extend(generate_voronoi_subdivisions(name, iso, admin, rings, city_pts))

    for feat in countries_geo["features"]:
        props = feat["properties"]
        admin = props.get("ADMIN") or props.get("NAME") or "Country"
        if admin == "Antarctica" or admin in ADMIN1_COUNTRIES:
            continue
        iso = props.get("ISO_A3") or props.get("ADM0_A3") or "UNK"
        if iso == "-99":
            iso = props.get("ADM0_A3") or "UNK"
        rings = extract_rings(feat["geometry"], simplify_eps=0.40)
        if not rings:
            continue
        base_name = props.get("NAME") or admin
        provinces.extend(generate_voronoi_subdivisions(base_name, iso, admin, rings, city_pts))

    # Spatial hash grid for fast O(N) neighbor detection
    CELL = 8.0
    grid = defaultdict(list)
    bboxes = []
    for idx, p in enumerate(provinces):
        p["id"] = idx
        xs = [pt[0] for r in p["rings"] for pt in r]
        ys = [pt[1] for r in p["rings"] for pt in r]
        bb = (min(xs), min(ys), max(xs), max(ys))
        bboxes.append(bb)
        gx0 = int(bb[0] // CELL) - 1
        gx1 = int(bb[2] // CELL) + 1
        gy0 = int(bb[1] // CELL) - 1
        gy1 = int(bb[3] // CELL) + 1
        for gx in range(gx0, gx1 + 1):
            for gy in range(gy0, gy1 + 1):
                grid[(gx, gy)].append(idx)

    neighbors = defaultdict(set)
    n = len(provinces)
    PAD = 2.4
    checked = set()
    for cell_list in grid.values():
        m = len(cell_list)
        if m < 2:
            continue
        for a in range(m):
            i = cell_list[a]
            ax0, ay0, ax1, ay1 = bboxes[i]
            pts_i = [pt for r in provinces[i]["rings"] for pt in r]
            for b in range(a + 1, m):
                j = cell_list[b]
                pair = (i, j) if i < j else (j, i)
                if pair in checked:
                    continue
                checked.add(pair)
                bx0, by0, bx1, by1 = bboxes[j]
                if ax1 + PAD < bx0 or bx1 + PAD < ax0 or ay1 + PAD < by0 or by1 + PAD < ay0:
                    continue
                pts_j = [pt for r in provinces[j]["rings"] for pt in r]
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
        ("London", "Paris"), ("Edinburgh", "IRL"), ("GBR", "NOR"),
        ("ESP", "MAR"), ("ITA", "TUN"), ("GRC", "TUR"), ("Istanbul", "Izmir"),
        ("DNK", "SWE"), ("SWE", "FIN"), ("EST", "FIN"),
        ("JPN", "KOR"), ("JPN", "TWN"), ("TWN", "CHN"),
        ("PHL", "TWN"), ("PHL", "MYS"), ("IDN", "MYS"), ("SGP", "MYS"),
        ("AUS", "NZL"), ("CUB", "USA"), ("CUB", "MEX"), ("CUB", "HTI"),
        ("DOM", "PRI"), ("LKA", "IND"), ("MDG", "MOZ"),
        ("ISL", "GBR"), ("ISL", "GRL"), ("GRL", "CAN"),
        ("USA", "RUS"),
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

    # Connect any isolated islands to nearest neighbor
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
    tur_count = sum(1 for p in out_provinces if p["iso"] == "TUR")
    print(f"Generated {len(out_provinces)} provinces (Turkey={tur_count}) -> {OUT_PATH} ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
