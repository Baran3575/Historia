#!/usr/bin/env python3
"""
Generate world_provinces.json from Natural Earth 50m states (for large nations)
and 110m countries (subdivided into HOI4-style city/region provinces via Voronoi
Sutherland-Hodgman polygon clipping), with automatic land + strait adjacency.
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

# Real-world city/province seeds (name, lon, lat, is_urban) for HOI4-style subdivision
COUNTRY_SEEDS = {
    "TUR": [
        ("Istanbul", 28.98, 41.01, True),
        ("Edirne", 26.56, 41.67, False),
        ("Bursa", 29.06, 40.19, False),
        ("Izmir", 27.14, 38.42, True),
        ("Ankara", 32.86, 39.93, True),
        ("Antalya", 30.71, 36.89, False),
        ("Konya", 32.49, 37.87, False),
        ("Adana", 35.33, 37.00, False),
        ("Samsun", 36.33, 41.29, False),
        ("Trabzon", 39.72, 41.00, False),
        ("Erzurum", 41.27, 39.90, False),
        ("Diyarbakir", 40.23, 37.91, False),
        ("Van", 43.38, 38.50, False),
    ],
    "DEU": [
        ("Berlin", 13.40, 52.52, True),
        ("Hamburg", 9.99, 53.55, True),
        ("Hanover", 9.73, 52.37, False),
        ("Cologne", 6.96, 50.94, True),
        ("Frankfurt", 8.68, 50.11, True),
        ("Stuttgart", 9.18, 48.78, False),
        ("Munich", 11.58, 48.14, True),
        ("Dresden", 13.74, 51.05, False),
    ],
    "FRA": [
        ("Paris", 2.35, 48.86, True),
        ("Lille", 3.06, 50.63, False),
        ("Normandy", -0.37, 49.18, False),
        ("Brittany", -2.76, 48.11, False),
        ("Strasbourg", 7.75, 48.57, False),
        ("Bordeaux", -0.58, 44.84, False),
        ("Lyon", 4.83, 45.76, True),
        ("Marseille", 5.37, 43.30, True),
    ],
    "GBR": [
        ("London", -0.12, 51.51, True),
        ("Bristol", -2.59, 51.45, False),
        ("Birmingham", -1.90, 52.49, True),
        ("Manchester", -2.24, 53.48, True),
        ("Edinburgh", -3.19, 55.95, False),
        ("Highlands", -4.22, 57.48, False),
    ],
    "ITA": [
        ("Milan", 9.19, 45.46, True),
        ("Turin", 7.69, 45.07, False),
        ("Venice", 12.32, 45.44, False),
        ("Florence", 11.25, 43.77, False),
        ("Rome", 12.50, 41.90, True),
        ("Naples", 14.27, 40.85, True),
        ("Palermo", 13.36, 38.12, False),
    ],
    "ESP": [
        ("Madrid", -3.70, 40.42, True),
        ("Barcelona", 2.17, 41.39, True),
        ("Valencia", -0.38, 39.47, False),
        ("Seville", -5.98, 37.39, False),
        ("Bilbao", -2.93, 43.26, False),
        ("Galicia", -8.41, 43.36, False),
    ],
    "POL": [
        ("Warsaw", 21.01, 52.23, True),
        ("Gdansk", 18.65, 54.35, False),
        ("Poznan", 16.93, 52.41, False),
        ("Wroclaw", 17.04, 51.11, False),
        ("Krakow", 19.94, 50.06, True),
        ("Lublin", 22.57, 51.25, False),
    ],
    "UKR": [
        ("Kyiv", 30.52, 50.45, True),
        ("Lviv", 24.03, 49.84, False),
        ("Kharkiv", 36.23, 49.99, True),
        ("Dnipro", 35.05, 48.46, False),
        ("Odesa", 30.72, 46.48, False),
        ("Crimea", 34.10, 44.95, False),
    ],
    "ROU": [
        ("Bucharest", 26.10, 44.43, True),
        ("Cluj", 23.62, 46.77, False),
        ("Iasi", 27.60, 47.16, False),
        ("Timisoara", 21.23, 45.75, False),
    ],
    "GRC": [
        ("Athens", 23.73, 37.98, True),
        ("Thessaloniki", 22.94, 40.64, False),
        ("Peloponnese", 22.37, 37.04, False),
    ],
    "SWE": [
        ("Stockholm", 18.07, 59.33, True),
        ("Gothenburg", 11.97, 57.71, False),
        ("Malmo", 13.00, 55.60, False),
        ("Lapland", 20.23, 67.86, False),
    ],
    "NOR": [
        ("Oslo", 10.75, 59.91, True),
        ("Bergen", 5.32, 60.39, False),
        ("Trondheim", 10.39, 63.43, False),
        ("Tromso", 18.96, 69.65, False),
    ],
    "FIN": [
        ("Helsinki", 24.94, 60.17, True),
        ("Tampere", 23.76, 61.50, False),
        ("Oulu", 25.47, 65.01, False),
    ],
    "IRN": [
        ("Tehran", 51.39, 35.69, True),
        ("Tabriz", 46.29, 38.08, False),
        ("Mashhad", 59.61, 36.26, False),
        ("Isfahan", 51.67, 32.65, False),
        ("Shiraz", 52.53, 29.59, False),
        ("Ahvaz", 48.67, 31.32, False),
    ],
    "SAU": [
        ("Riyadh", 46.68, 24.71, True),
        ("Jeddah", 39.19, 21.49, True),
        ("Dammam", 50.10, 26.42, False),
        ("Tabuk", 36.57, 28.38, False),
    ],
    "IRQ": [
        ("Baghdad", 44.36, 33.31, True),
        ("Mosul", 43.13, 36.34, False),
        ("Basra", 47.78, 30.51, False),
    ],
    "EGY": [
        ("Cairo", 31.24, 30.04, True),
        ("Alexandria", 29.92, 31.20, True),
        ("Aswan", 32.90, 24.09, False),
        ("Sinai", 33.80, 29.50, False),
    ],
    "MAR": [
        ("Rabat", -6.85, 34.02, True),
        ("Casablanca", -7.59, 33.57, True),
        ("Marrakesh", -7.98, 31.63, False),
    ],
    "DZA": [
        ("Algiers", 3.06, 36.75, True),
        ("Oran", -0.63, 35.70, False),
        ("Constantine", 6.61, 36.37, False),
        ("Tamanrasset", 5.52, 22.79, False),
    ],
    "JPN": [
        ("Tokyo", 139.69, 35.69, True),
        ("Osaka", 135.50, 34.69, True),
        ("Nagoya", 136.91, 35.18, False),
        ("Sendai", 140.87, 38.27, False),
        ("Sapporo", 141.35, 43.06, False),
        ("Fukuoka", 130.40, 33.59, False),
    ],
    "KOR": [
        ("Seoul", 126.98, 37.57, True),
        ("Busan", 129.08, 35.18, True),
    ],
    "PAK": [
        ("Islamabad", 73.05, 33.68, True),
        ("Lahore", 74.36, 31.52, True),
        ("Karachi", 67.01, 24.86, True),
        ("Quetta", 67.00, 30.18, False),
    ],
    "KAZ": [
        ("Astana", 71.43, 51.16, True),
        ("Almaty", 76.89, 43.24, True),
        ("Aktobe", 57.17, 50.28, False),
        ("Atyrau", 51.92, 47.12, False),
    ],
    "MEX": [
        ("Mexico City", -99.13, 19.43, True),
        ("Guadalajara", -103.35, 20.66, False),
        ("Monterrey", -100.32, 25.69, True),
        ("Yucatan", -89.59, 20.97, False),
        ("Sonora", -110.96, 29.07, False),
    ],
    "ARG": [
        ("Buenos Aires", -58.38, -34.60, True),
        ("Cordoba", -64.18, -31.42, False),
        ("Mendoza", -68.84, -32.89, False),
        ("Patagonia", -67.50, -45.86, False),
    ],
    "NGA": [
        ("Lagos", 3.38, 6.52, True),
        ("Abuja", 7.49, 9.08, True),
        ("Kano", 8.59, 12.00, False),
    ],
    "ETH": [
        ("Addis Ababa", 38.74, 9.03, True),
        ("Tigray", 39.47, 13.50, False),
        ("Ogaden", 43.50, 6.80, False),
    ],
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


def clip_polygon_half_plane(poly, a, b):
    """Clip polygon `poly` to half-plane closer to `a` than `b`."""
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


def extract_rings(geom, simplify_eps=0.55):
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
        if len(simp) >= 4 and polygon_area(simp) >= 3.0:
            rings.append(simp)
    return rings


def classify_terrain(name: str, iso: str, lon: float, lat: float, force_urban: bool = False) -> str:
    n_low = name.lower()
    if force_urban or any(k in n_low for k in [
        "tokyo", "beijing", "shanghai", "london", "paris", "new york", "moscow",
        "istanbul", "berlin", "delhi", "seoul", "singapore", "ankara", "izmir",
        "cairo", "rome", "madrid", "warsaw", "kyiv", "tehran", "riyadh", "baghdad"
    ]):
        return "urban"
    if abs(lat) > 62 or any(k in n_low for k in ["siberia", "yakut", "chukot", "yamal", "nunavut", "yukon", "greenland", "iceland", "alaska", "magadan", "murmansk", "kamchatka", "lapland"]):
        return "tundra"
    if (14 <= lat <= 33 and -17 <= lon <= 60) or any(k in n_low for k in ["sahara", "arabia", "saudi", "oman", "yemen", "libya", "algeria", "mauritania", "mali", "niger", "chad", "sudan", "jordan", "xinjiang", "gobi", "nevada", "arizona", "western australia", "sinai", "aswan", "tamanrasset", "riyadh", "tabuk", "basra"]):
        return "desert"
    if (-12 <= lat <= 12 and (-78 <= lon <= -48 or 9 <= lon <= 32 or 95 <= lon <= 150)) or any(k in n_low for k in ["amazon", "congo", "papua", "kalimantan", "sumatra", "java", "borneo", "vietnam", "myanmar", "cambodia", "laos", "malaysia"]):
        return "jungle"
    if any(k in n_low for k in ["tibet", "xizang", "qinghai", "sichuan", "yunnan", "nepal", "bhutan", "switzerland", "austria", "afghanistan", "tajikistan", "kyrgyzstan", "armenia", "georgia", "peru", "bolivia", "chile", "colorado", "montana", "wyoming", "kashmir", "himachal", "uttarakhand", "dagestan", "chechnya", "norway", "erzurum", "van", "trabzon", "tabriz", "highlands", "bergen", "tromso"]):
        return "mountains"
    if any(k in n_low for k in ["poland", "belarus", "ukraine", "hungary", "netherlands", "denmark", "england", "france", "germany", "texas", "kansas", "iowa", "illinois", "pampas", "argentina", "kazakhstan", "konya", "adana", "edirne", "normandy", "brittany", "warsaw", "poznan", "kyiv", "dnipro", "odesa"]):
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

    # 1. Admin-1 states for the 9 giant nations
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
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(name, iso, lon, lat),
            "rings": rings,
        })

    # 2. Admin-0 countries (with Voronoi city subdivision where configured)
    for feat in countries_geo["features"]:
        props = feat["properties"]
        admin = props.get("ADMIN") or props.get("NAME") or "Country"
        if admin == "Antarctica" or admin in ADMIN1_COUNTRIES:
            continue
        iso = props.get("ISO_A3") or props.get("ADM0_A3") or "UNK"
        if iso == "-99":
            iso = props.get("ADM0_A3") or "UNK"
        rings = extract_rings(feat["geometry"], simplify_eps=0.45)
        if not rings:
            continue

        seeds = COUNTRY_SEEDS.get(iso)
        if seeds and len(seeds) > 1:
            proj_seeds = [(s[0], project(s[1], s[2]), s[1], s[2], s[3]) for s in seeds]
            any_added = False
            for i, (sname, spt, slon, slat, is_urb) in enumerate(proj_seeds):
                cell_rings = []
                for ring in rings:
                    poly = ring[:-1] if ring[0] == ring[-1] else list(ring)
                    for j, (_, other_pt, _, _, _) in enumerate(proj_seeds):
                        if i == j:
                            continue
                        poly = clip_polygon_half_plane(poly, spt, other_pt)
                        if len(poly) < 3:
                            break
                    if len(poly) >= 3:
                        closed = poly + [poly[0]]
                        if polygon_area(closed) >= 2.0:
                            cell_rings.append(closed)
                if cell_rings:
                    any_added = True
                    total_area = sum(polygon_area(r) for r in cell_rings)
                    largest = max(cell_rings, key=polygon_area)
                    cx, cy = polygon_centroid(largest)
                    provinces.append({
                        "name": sname,
                        "iso": iso,
                        "countryName": admin,
                        "center": [cx, cy],
                        "area": round(total_area, 1),
                        "terrain": classify_terrain(sname, iso, slon, slat, force_urban=is_urb),
                        "rings": cell_rings,
                    })
            if any_added:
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
            "center": [cx, cy],
            "area": round(total_area, 1),
            "terrain": classify_terrain(admin, iso, lon, lat),
            "rings": rings,
        })

    bboxes = []
    for idx, p in enumerate(provinces):
        p["id"] = idx
        xs = [pt[0] for r in p["rings"] for pt in r]
        ys = [pt[1] for r in p["rings"] for pt in r]
        bboxes.append((min(xs), min(ys), max(xs), max(ys)))

    neighbors = defaultdict(set)
    n = len(provinces)
    PAD = 3.2
    for i in range(n):
        ax0, ay0, ax1, ay1 = bboxes[i]
        pts_i = [pt for r in provinces[i]["rings"] for pt in r]
        for j in range(i + 1, n):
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
        ("London", "Paris"), ("London", "Normandy"), ("Birmingham", "IRL"),
        ("Highlands", "Bergen"), ("Seville", "Rabat"), ("Palermo", "TUN"),
        ("Athens", "Izmir"), ("Istanbul", "Bursa"), ("DNK", "Malmo"),
        ("Stockholm", "Helsinki"), ("EST", "Helsinki"), ("Busan", "Fukuoka"),
        ("Fukuoka", "TWN"), ("TWN", "Fujian"), ("PHL", "TWN"),
        ("PHL", "Sabah"), ("IDN", "MYS"), ("SGP", "MYS"),
        ("Sumatra", "MYS"), ("Java", "Sumatra"), ("Kalimantan", "Sulawesi"),
        ("Sulawesi", "Papua"), ("Papua", "Queensland"), ("AUS", "NZL"),
        ("Tasmania", "Victoria"), ("CUB", "Florida"), ("CUB", "Yucatan"),
        ("CUB", "HTI"), ("DOM", "PRI"), ("LKA", "Tamil Nadu"),
        ("MDG", "MOZ"), ("ISL", "Highlands"), ("ISL", "GRL"),
        ("GRL", "Nunavut"), ("Alaska", "Chukotka"), ("Sakhalin", "Sapporo"),
        ("Hainan", "Guangdong"),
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
    isolated = sum(1 for p in out_provinces if not p["neighbors"])
    print(f"Generated {len(out_provinces)} provinces -> {OUT_PATH} ({size_kb:.1f} KB), isolated={isolated}")


if __name__ == "__main__":
    main()
