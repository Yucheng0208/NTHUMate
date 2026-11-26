#!/usr/bin/env python3
"""Builds Shared/Resources/nearby_food.json: restaurants, cafés and drink shops on and around
NTHU's main campus, from OpenStreetMap (© OpenStreetMap contributors, ODbL).

Run it before a release to refresh the bundled list:

    python3 scripts/fetch_nearby_food.py

The public Overpass API is meant for occasional, human-run queries, so the app ships this snapshot
instead of querying Overpass from every install.
"""
import json
import math
import sys
import time
import urllib.parse
import urllib.request
from datetime import date
from pathlib import Path

CENTER = (24.7942, 120.9935)          # main campus
RADIUS = 1200                          # metres around CENTER
MAIN_GATE = (24.796377, 120.996881)    # 大門 (光復路; 北校門 in campus_map.json)
ENDPOINT = "https://overpass-api.de/api/interpreter"
OUT = Path(__file__).resolve().parent.parent / "Shared" / "Resources" / "nearby_food.json"

QUERY = f"""
[out:json][timeout:90];
(
  nwr["amenity"~"^(restaurant|cafe|fast_food|food_court|ice_cream|bar|pub)$"](around:{RADIUS},{CENTER[0]},{CENTER[1]});
  nwr["shop"~"^(bakery|beverages|tea|coffee|pastry|deli)$"](around:{RADIUS},{CENTER[0]},{CENTER[1]});
);
out center tags;
(
  way["amenity"="university"]["name"~"清華大學"](around:300,{CENTER[0]},{CENTER[1]});
  relation["amenity"="university"]["name"~"清華大學"](around:300,{CENTER[0]},{CENTER[1]});
);
out geom;
"""

# Names that mark a place as gone.
CLOSED_MARKS = ("倒了", "已歇業", "歇業", "停業", "已關", "closed", "Closed")


def fetch() -> dict:
    data = urllib.parse.urlencode({"data": QUERY}).encode()
    wait = 10
    for attempt in range(6):
        req = urllib.request.Request(ENDPOINT, data=data, headers={"User-Agent": "NTHUMate-data-script"})
        try:
            with urllib.request.urlopen(req, timeout=150) as r:
                return json.loads(r.read().decode("utf-8"))
        except Exception as e:  # busy server (429/504) or a truncated reply
            print(f"attempt {attempt + 1} failed: {e}; retrying in {wait}s", file=sys.stderr)
            time.sleep(wait)
            wait *= 2
    sys.exit("Overpass did not answer; try again later.")


def distance_m(a, b) -> float:
    lat1, lon1, lat2, lon2 = map(math.radians, (*a, *b))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 6_371_000 * 2 * math.asin(math.sqrt(h))


def campus_rings(elements):
    """Outer rings of the campus boundary (way or multipolygon relation)."""
    rings = []
    for e in elements:
        if e.get("tags", {}).get("amenity") != "university":
            continue
        if e["type"] == "way" and e.get("geometry"):
            rings.append([(p["lat"], p["lon"]) for p in e["geometry"]])
        elif e["type"] == "relation":
            for m in e.get("members", []):
                if m.get("role") in ("outer", "") and m.get("geometry"):
                    rings.append([(p["lat"], p["lon"]) for p in m["geometry"]])
    return rings


def inside(point, rings) -> bool:
    lat, lon = point
    hit = False
    for ring in rings:
        for (y1, x1), (y2, x2) in zip(ring, ring[1:] + ring[:1]):
            if (y1 > lat) != (y2 > lat) and lon < (x2 - x1) * (lat - y1) / (y2 - y1) + x1:
                hit = not hit
    return hit


def main():
    elements = fetch()["elements"]
    rings = campus_rings(elements)
    places = []
    for e in elements:
        t = e.get("tags", {})
        kind = t.get("amenity") or t.get("shop")
        name = t.get("name") or t.get("name:zh") or t.get("brand")
        if not name or kind == "university" or any(m in name for m in CLOSED_MARKS):
            continue
        if t.get("disused") == "yes" or "disused:amenity" in t:
            continue
        lat = e.get("lat") or e.get("center", {}).get("lat")
        lon = e.get("lon") or e.get("center", {}).get("lon")
        if lat is None or lon is None:
            continue
        street = " ".join(x for x in (t.get("addr:city"), t.get("addr:district"), t.get("addr:street"), t.get("addr:housenumber")) if x)
        places.append({
            "id": f"osm-{e['type']}-{e['id']}",
            "name": name,
            "nameEn": t.get("name:en"),
            "kind": kind,
            "cuisine": [c.strip() for c in t.get("cuisine", "").split(";") if c.strip()],
            "lat": round(lat, 6),
            "lon": round(lon, 6),
            "onCampus": inside((lat, lon), rings) if rings else False,
            "distance": round(distance_m(MAIN_GATE, (lat, lon))),
            "hours": t.get("opening_hours"),
            "phone": t.get("phone") or t.get("contact:phone"),
            "website": t.get("website") or t.get("contact:website"),
            "address": street or None,
        })
    places.sort(key=lambda p: p["distance"])
    out = {
        "generated": date.today().isoformat(),
        "attribution": "© OpenStreetMap contributors (ODbL)",
        "origin": {"name": "大門", "lat": MAIN_GATE[0], "lon": MAIN_GATE[1]},
        "places": places,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(places)} places ({sum(p['onCampus'] for p in places)} on campus; campus rings: {len(rings)}) -> {OUT}")


if __name__ == "__main__":
    main()
