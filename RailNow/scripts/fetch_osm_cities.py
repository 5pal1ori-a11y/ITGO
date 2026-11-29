#!/usr/bin/env python3
"""OpenStreetMap(Overpass API)에서 서울 밖 도시철도 노선의 역 순서와 좌표를 받아 온다(ODbL 1.0).

사용: python3 scripts/fetch_osm_cities.py out.json
노선(route=subway/light_rail/monorail) 관계의 정차역(stop 역할) 순서를 그대로 쓴다.
같은 노선의 두 방향 관계 중 정차역이 더 많은 쪽을 고른다.
"""
import json
import re
import sys
import time
import urllib.parse
import urllib.request

CITIES = {
    "대전": (36.20, 127.25, 36.50, 127.55),
    "부산": (34.95, 128.75, 35.45, 129.32),
    "대구": (35.70, 128.35, 36.05, 128.80),
    "광주": (35.05, 126.70, 35.25, 127.00),
}
ENDPOINTS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]


def query(bbox):
    s, w, n, e = bbox
    q = f"""[out:json][timeout:180];
relation["route"~"^(subway|light_rail|monorail)$"]({s},{w},{n},{e});
out body;
>;
out body qt;"""
    last = None
    for url in ENDPOINTS:
        for attempt in range(3):
            try:
                req = urllib.request.Request(url, data=urllib.parse.urlencode({"data": q}).encode(),
                                             headers={"User-Agent": "itgo-data-build/1.0"})
                with urllib.request.urlopen(req, timeout=240) as r:
                    return json.load(r)
            except Exception as ex:  # 다시 시도
                last = ex
                time.sleep(10 * (attempt + 1))
    raise SystemExit(f"Overpass 실패: {last}")


def clean(name):
    name = re.sub(r"\(.*?\)", "", name or "").strip()
    name = re.sub(r"\s*(승강장|정류장)$", "", name).strip()
    if name.endswith("역") and len(name) > 2:
        name = name[:-1]
    return name


def main(dst):
    out = {"generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "cities": {}}
    for city, bbox in CITIES.items():
        d = query(bbox)
        nodes = {el["id"]: el for el in d["elements"] if el["type"] == "node"}
        ways = {el["id"]: el for el in d["elements"] if el["type"] == "way"}
        rels = [el for el in d["elements"] if el["type"] == "relation" and el.get("tags", {}).get("route")]
        lines = {}
        for r in rels:
            t = r.get("tags", {})
            stops = []
            for m in r.get("members", []):
                if not m.get("role", "").startswith("stop"):
                    continue
                el = nodes.get(m["ref"]) if m["type"] == "node" else None
                if el is None and m["type"] == "way" and m["ref"] in ways:
                    w = ways[m["ref"]]
                    pts = [nodes[i] for i in w.get("nodes", []) if i in nodes]
                    if pts:
                        el = {"lat": sum(p["lat"] for p in pts) / len(pts), "lon": sum(p["lon"] for p in pts) / len(pts), "tags": w.get("tags", {})}
                if el is None:
                    continue
                tg = el.get("tags", {})
                name = clean(tg.get("name:ko") or tg.get("name") or "")
                if not name or (stops and stops[-1]["name"] == name):
                    continue
                stops.append({"name": name, "lat": round(el["lat"], 5), "lon": round(el["lon"], 5)})
            if len(stops) < 2:
                continue
            key = t.get("ref") or re.sub(r"[:(].*$", "", t.get("name", "")).strip()
            entry = {"key": key, "name": t.get("name:ko") or t.get("name", ""), "ref": t.get("ref", ""),
                     "colour": t.get("colour", ""), "route": t.get("route"), "operator": t.get("operator", ""),
                     "relation": r["id"], "stops": stops}
            if key not in lines or len(stops) > len(lines[key]["stops"]):
                lines[key] = entry
        out["cities"][city] = list(lines.values())
        print(city, [(l["key"], l["name"], len(l["stops"])) for l in out["cities"][city]])
        time.sleep(5)
    json.dump(out, open(dst, "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main(sys.argv[1])
