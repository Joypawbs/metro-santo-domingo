#!/usr/bin/env python3
"""Compara la ubicación de cada estación del Metro en los datos de la app con la de OpenStreetMap.

Solo lee: imprime una tabla y un bloque JSON con la posición de OSM de cada estación, su distancia a
la de los datos oficiales y la distancia de cada una a la vía más cercana. Sirve para revisar a mano
las coordenadas de tools/referencia/data/officialTransitData.ts; no cambia ningún archivo.

Uso: python3 tools/trazados/estaciones_osm.py
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generar as g  # noqa: E402


def palabras(texto: str) -> set[str]:
    vacias = {"de", "la", "el", "los", "las", "del", "y", "metro"}
    return {p for p in g.normalizar(texto).replace("-", " ").split() if p not in vacias}


def parecido(a: str, b: str) -> float:
    pa, pb = palabras(a), palabras(b)
    if not pa or not pb:
        return 0.0
    return len(pa & pb) / min(len(pa), len(pb))


def main() -> int:
    red = json.loads(g.RED.read_text(encoding="utf-8"))
    print("Vías de Metro en OSM…")
    rieles = g.grafo_de_vias(g.overpass(
        '(way["railway"~"^(subway|light_rail)$"];'
        'way["railway"="construction"]["construction"~"^(subway|light_rail)$"];'
        'way["railway"="rail"]["name"~"Metro|L[ií]nea [12]",i];'
        'relation["route"~"^(subway|light_rail)$"];way(r);'
        ');out body geom;'), puente=40.0)
    print("Estaciones de Metro en OSM…")
    osm = []
    for el in g.overpass('(nwr["railway"="station"]["station"~"subway|light_rail"];'
                         'nwr["public_transport"="station"]["subway"="yes"];'
                         'nwr["railway"="construction"]["construction"="station"];'
                         'nwr["railway"="proposed"]["proposed"="station"];'
                         ');out tags center;'):
        lat = el.get("lat", el.get("center", {}).get("lat"))
        lon = el.get("lon", el.get("center", {}).get("lon"))
        if lat is None:
            continue
        osm.append({"tipo": el["type"], "id": el["id"], "lat": lat, "lng": lon, "tags": el.get("tags", {})})
    print(f"  {len(osm)} estaciones en OSM:")
    for e in sorted(osm, key=lambda e: e["tags"].get("name", "")):
        t = e["tags"]
        print(f"    {e['tipo'][0]}{e['id']:<12} {e['lat']:.6f},{e['lng']:.6f}  «{t.get('name', '')}» "
              f"line={t.get('line', '')} ref={t.get('ref', '')} railway={t.get('railway', '')}")

    def a_via(lat, lng):
        """Metros hasta el tramo de vía más cercano (no solo hasta el nodo más cercano)."""
        cerca = rieles.cercanos((lat, lng), 3000, 40)
        if not cerca:
            return None
        mejor = cerca[0][0]
        for _, n in cerca:
            for m, _ in rieles.ady.get(n, []):
                mejor = min(mejor, g.distancia_a_segmento((lat, lng), rieles.pos[n], rieles.pos[m]))
        return round(mejor, 1)

    resultado = []
    print("\nEstación de la app → mejor coincidencia en OSM:")
    for st in sorted((s for s in red["stations"] if s["lineId"].startswith("L")),
                     key=lambda s: (s["lineId"], s["order"])):
        p0 = (st["coordinates"]["lat"], st["coordinates"]["lng"])
        # Con el mismo nombre, el nodo de la estación antes que el contorno de un andén
        cands = sorted(((parecido(st["officialName"], e["tags"].get("name", "")),
                         -g.metros(p0, (e["lat"], e["lng"])), e) for e in osm),
                       key=lambda x: (x[0], x[2]["tipo"] == "node", x[1]), reverse=True)
        fila = {"id": st["id"], "nombre": st["officialName"], "app": {"lat": p0[0], "lng": p0[1]},
                "app_a_via_m": a_via(*p0)}
        if cands and cands[0][0] >= 0.5:
            _, d, e = cands[0]
            fila.update({"osm": {"lat": round(e["lat"], 6), "lng": round(e["lng"], 6)},
                         "osm_id": f"{e['tipo']}/{e['id']}", "osm_nombre": e["tags"].get("name", ""),
                         "parecido": round(cands[0][0], 2), "distancia_m": round(-d),
                         "osm_a_via_m": a_via(e["lat"], e["lng"])})
            otros = [f"«{c[2]['tags'].get('name', '')}» {-c[1]:.0f} m" for c in cands[1:3] if c[0] >= 0.5]
            print(f"  {st['id']:34s} {-d:6.0f} m  «{fila['osm_nombre']}» ({fila['osm_id']}) "
                  f"vía: app {fila['app_a_via_m']} m, osm {fila['osm_a_via_m']} m"
                  + (f"  · otras: {', '.join(otros)}" if otros else ""))
        else:
            print(f"  {st['id']:34s}  sin coincidencia por nombre (vía: app {fila['app_a_via_m']} m)")
        resultado.append(fila)
    print("\n--- JSON ---")
    print(json.dumps(resultado, ensure_ascii=False))
    print("--- FIN JSON ---")
    return 0


if __name__ == "__main__":
    sys.exit(main())
