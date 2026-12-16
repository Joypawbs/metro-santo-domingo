#!/usr/bin/env python3
"""Genera ios/MetroSD/Resources/trazados.json: el recorrido real de cada línea sobre el mapa.

Antes el mapa unía las estaciones con rectas, que cruzaban manzanas y casas. Este script saca la
geometría de OpenStreetMap (© colaboradores de OpenStreetMap, licencia ODbL) y la guarda en la app,
así el mapa no necesita red para dibujar las líneas:

- Metro: las vías de OSM (railway=subway / light_rail, también en construcción) y el camino más
  corto por ellas entre cada par de estaciones seguidas.
- Teleférico: los cables de OSM (aerialway=*), igual que el Metro.
- Corredores SIT y OMSA: primero la relación de ruta de autobús de OSM que corresponde al corredor;
  si no la hay o no cubre un tramo, la ruta por calles de OSRM (motor de rutas sobre datos de OSM)
  entre las dos paradas.

Si un tramo no se puede trazar, queda recto entre las dos estaciones (como antes) y se marca en el
resumen. Las coordenadas de las estaciones no cambian: salen de red.json.

Solo usa la biblioteca estándar de Python. Necesita red: corre en GitHub Actions
(.github/workflows/trazados.yml), que sube el resultado a la rama.

Uso: python3 tools/trazados/generar.py [--salida RUTA]
"""
from __future__ import annotations

import argparse
import heapq
import json
import math
import sys
import time
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
RED = RAIZ / "ios/MetroSD/Resources/red.json"
SALIDA = RAIZ / "ios/MetroSD/Resources/trazados.json"

# Instancias públicas de Overpass con los mismos datos de OSM: si la principal da 502, la siguiente
OVERPASS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
            "https://overpass.private.coffee/api/interpreter"]
# Rutas por calles sobre datos de OSM: el servidor de demostración de OSRM (en carro) y el de
# FOSSGIS (a pie, sin sentidos únicos). Se queda con el recorrido más corto de los que hay.
OSRM_CARRO = "https://router.project-osrm.org/route/v1/driving/"
OSRM_PIE = "https://routing.openstreetmap.de/routed-foot/route/v1/driving/"
AGENTE = "metro-santo-domingo-trazados/1.0 (+https://github.com/Joypawbs/metro-santo-domingo)"
# Gran Santo Domingo (sur, oeste, norte, este)
BBOX = (18.38, -70.10, 18.62, -69.70)

# Palabras para reconocer la relación de autobús de OSM de cada corredor (nombre o ref)
CLAVES_BUS = {
    "SIT_NC": ["núñez de cáceres", "nunez de caceres"],
    "SIT_WC": ["churchill"],
    "SIT_CG": ["charles de gaulle"],
    "SIT_IN": ["independencia"],
    "OMSA_27": ["27 de febrero"],
    "OMSA_JFK": ["kennedy"],
    "OMSA_LUP": ["luperón", "luperon"],
    "OMSA_LIN": ["lincoln"],
    "OMSA_CJB": ["juan bosch"],
    "OMSA_NB": ["barquita"],
    "OMSA_DS": ["domingo savio"],
    "OMSA_EBUS": ["ebus", "cultural", "eléctrico", "electrico"],
}

# Distancia máxima de una estación a la vía o calle para engancharla (metros)
ENGANCHE = {"METRO": 350.0, "TELEFERICO": 250.0, "BUS": 200.0}
# Un tramo más largo que esto veces la recta se considera sospechoso
DESVIO_MAX = {"METRO": 1.8, "TELEFERICO": 1.4, "BUS": 3.0}
# Tolerancia de simplificación (metros): menos puntos sin cambiar la forma a la vista
TOLERANCIA = 3.0


# ---------------------------------------------------------------- geometría

def metros(a: tuple[float, float], b: tuple[float, float]) -> float:
    lat = math.radians((a[0] + b[0]) / 2)
    dy = (a[0] - b[0]) * 111_320.0
    dx = (a[1] - b[1]) * 111_320.0 * math.cos(lat)
    return math.hypot(dx, dy)


def largo(pts: list[tuple[float, float]]) -> float:
    return sum(metros(p, q) for p, q in zip(pts, pts[1:]))


def distancia_a_segmento(p, a, b) -> float:
    lat = math.radians(p[0])
    k = math.cos(lat)
    ax, ay = (a[1] - p[1]) * k, a[0] - p[0]
    bx, by = (b[1] - p[1]) * k, b[0] - p[0]
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / l2))
    x, y = ax + t * dx, ay + t * dy
    return math.hypot(x, y) * 111_320.0


def simplificar(pts: list[tuple[float, float]], tol: float = TOLERANCIA) -> list[tuple[float, float]]:
    """Douglas-Peucker; conserva el primer y el último punto (las estaciones)."""
    if len(pts) < 3:
        return list(pts)
    marcar = [False] * len(pts)
    marcar[0] = marcar[-1] = True
    pila = [(0, len(pts) - 1)]
    while pila:
        i, j = pila.pop()
        mejor, idx = 0.0, -1
        for k in range(i + 1, j):
            d = distancia_a_segmento(pts[k], pts[i], pts[j])
            if d > mejor:
                mejor, idx = d, k
        if idx >= 0 and mejor > tol:
            marcar[idx] = True
            pila.append((i, idx))
            pila.append((idx, j))
    return [p for p, m in zip(pts, marcar) if m]


class Grafo:
    """Grafo no dirigido de nodos de OSM, con peso = metros."""

    def __init__(self) -> None:
        self.pos: dict[int, tuple[float, float]] = {}
        self.ady: dict[int, list[tuple[int, float]]] = {}

    def agregar_via(self, nodos: list[int], geom: list[tuple[float, float]]) -> None:
        for n, g in zip(nodos, geom):
            self.pos[n] = g
            self.ady.setdefault(n, [])
        for a, b in zip(nodos, nodos[1:]):
            d = metros(self.pos[a], self.pos[b])
            self.ady[a].append((b, d))
            self.ady[b].append((a, d))

    def cerrar_huecos(self, extremos: list[int], maximo: float) -> int:
        """Une el final de una vía con el nodo más cercano de otra si están a menos de `maximo` metros.
        En OSM, un túnel y el viaducto que le sigue a veces no comparten nodo y el Metro queda partido."""
        comp = self.componentes()
        unidos = 0
        for n in set(extremos):
            if len(self.ady.get(n, [])) > 1:
                continue  # no es un final suelto
            mejor = None
            for k, q in self.pos.items():
                if comp[k] == comp[n]:
                    continue
                d = metros(self.pos[n], q)
                if d <= maximo and (mejor is None or d < mejor[0]):
                    mejor = (d, k)
            if mejor:
                d, k = mejor
                self.ady[n].append((k, d))
                self.ady[k].append((n, d))
                unidos += 1
        return unidos

    def componentes(self) -> dict[int, int]:
        comp: dict[int, int] = {}
        for inicio in self.pos:
            if inicio in comp:
                continue
            pila = [inicio]
            comp[inicio] = inicio
            while pila:
                n = pila.pop()
                for m, _ in self.ady.get(n, []):
                    if m not in comp:
                        comp[m] = inicio
                        pila.append(m)
        return comp

    def cercanos(self, p: tuple[float, float], maximo: float, n: int = 12) -> list[tuple[float, int]]:
        """Los n nodos más cercanos a p dentro de `maximo` metros, como (distancia, nodo)."""
        hallados = [(metros(p, q), k) for k, q in self.pos.items()]
        return sorted(x for x in hallados if x[0] <= maximo)[:n]

    def camino(self, origenes: list[tuple[float, int]],
               destinos: list[tuple[float, int]]) -> list[tuple[float, float]] | None:
        """Dijkstra desde varios nodos de salida (con su distancia a la estación como costo inicial)
        hasta el mejor nodo de llegada. Así una estación junto a dos líneas que se cruzan engancha la
        vía de su propia línea: la que conecta con la estación anterior."""
        dist: dict[int, float] = {}
        previo: dict[int, int] = {}
        cola: list[tuple[float, int]] = []
        for d0, n in origenes:
            c = d0 * 2
            if c < dist.get(n, math.inf):
                dist[n] = c
                heapq.heappush(cola, (c, n))
        llegada = {n: d0 * 2 for d0, n in destinos}
        mejor, fin = math.inf, None
        while cola:
            d, n = heapq.heappop(cola)
            if d > dist.get(n, math.inf) or d >= mejor:
                continue
            if n in llegada and d + llegada[n] < mejor:
                mejor, fin = d + llegada[n], n
            for m, w in self.ady.get(n, []):
                nd = d + w
                if nd < dist.get(m, math.inf):
                    dist[m] = nd
                    previo[m] = n
                    heapq.heappush(cola, (nd, m))
        if fin is None:
            return None
        ruta = [fin]
        while ruta[-1] in previo:
            ruta.append(previo[ruta[-1]])
        return [self.pos[k] for k in reversed(ruta)]


# ---------------------------------------------------------------- red

def pedir(url: str, datos: bytes | None = None, intentos: int = 4) -> dict:
    espera = 5.0
    for i in range(intentos):
        try:
            req = urllib.request.Request(url, data=datos, headers={"User-Agent": AGENTE})
            with urllib.request.urlopen(req, timeout=180) as r:
                return json.load(r)
        except Exception as e:  # noqa: BLE001 — se reintenta cualquier fallo de red
            if i == intentos - 1:
                raise
            print(f"  reintento {i + 1} tras error: {e}", file=sys.stderr)
            time.sleep(espera)
            espera *= 2
    raise RuntimeError("inalcanzable")


def overpass(consulta: str) -> list[dict]:
    s, w, n, e = BBOX
    q = f"[out:json][timeout:170][bbox:{s},{w},{n},{e}];{consulta}"
    datos = urllib.parse.urlencode({"data": q}).encode()
    for i, url in enumerate(OVERPASS):
        try:
            return pedir(url, datos)["elements"]
        except Exception as e:  # noqa: BLE001
            if i == len(OVERPASS) - 1:
                raise
            print(f"  {url} no responde ({e}); pruebo otra instancia", file=sys.stderr)
    raise RuntimeError("inalcanzable")


def grafo_de_vias(elementos: list[dict], puente: float = 0.0) -> Grafo:
    g = Grafo()
    extremos: list[int] = []
    for el in elementos:
        if el.get("type") != "way" or "geometry" not in el:
            continue
        geom = [(p["lat"], p["lon"]) for p in el["geometry"] if p]
        if len(geom) == len(el.get("nodes", [])) and len(geom) > 1:
            g.agregar_via(el["nodes"], geom)
            extremos += [el["nodes"][0], el["nodes"][-1]]
    if puente > 0:
        g.cerrar_huecos(extremos, puente)
    return g


def osrm_una(base: str, a, b) -> list[tuple[float, float]] | None:
    coords = f"{a[1]:.6f},{a[0]:.6f};{b[1]:.6f},{b[0]:.6f}"
    url = f"{base}{coords}?overview=full&geometries=geojson"
    time.sleep(1.1)  # política de uso de los servidores públicos: pocas consultas, sin ráfagas
    try:
        r = pedir(url, intentos=3)
    except Exception as e:  # noqa: BLE001
        print(f"  {base.split('/')[2]} falló: {e}", file=sys.stderr)
        return None
    if r.get("code") != "Ok" or not r.get("routes"):
        return None
    return [(c[1], c[0]) for c in r["routes"][0]["geometry"]["coordinates"]]


def osrm(a, b) -> tuple[list[tuple[float, float]], str] | None:
    """El recorrido por calles más corto entre a y b. En una avenida con isleta, la ruta en carro de
    una parada a la otra puede dar la vuelta en U; por eso también se prueba al revés y a pie."""
    candidatos = []
    ida = osrm_una(OSRM_CARRO, a, b)
    if ida:
        candidatos.append((ida, "osrm-calles"))
    vuelta = osrm_una(OSRM_CARRO, b, a)
    if vuelta:
        candidatos.append((list(reversed(vuelta)), "osrm-calles"))
    mejor = min(candidatos, key=lambda c: largo(c[0]), default=None)
    if mejor is None or largo(mejor[0]) > metros(a, b) * 1.35 + 150:
        pie = osrm_una(OSRM_PIE, a, b)
        if pie:
            candidatos.append((pie, "osrm-calles-pie"))
    return min(candidatos, key=lambda c: largo(c[0]), default=None)


# ---------------------------------------------------------------- trazado por línea

def tramo_en_grafo(g: Grafo, a, b, enganche: float):
    oa, ob = g.cercanos(a, enganche), g.cercanos(b, enganche)
    if not oa or not ob:
        return None
    c = g.camino(oa, ob)
    return c if c and len(c) > 1 else None


def normalizar(texto: str) -> str:
    import unicodedata
    t = unicodedata.normalize("NFD", texto.lower())
    t = "".join(c for c in t if unicodedata.category(c) != "Mn")
    return " ".join(t.replace("estacion", "").split())


def diagnosticar_estaciones(lejos: list[dict], rieles: Grafo) -> None:
    # Qué hay en OSM junto a las estaciones sin vía cerca, para saber qué etiqueta falta en la consulta
    partes = "".join(f'way(around:250,{st["coordinates"]["lat"]},{st["coordinates"]["lng"]})["railway"];'
                     for st in lejos[:30])
    conteo: dict[str, int] = {}
    for el in overpass(f"({partes});out tags;"):
        t = el.get("tags", {})
        clave = " ".join(f"{k}={t[k]}" for k in ("railway", "construction", "tunnel", "bridge", "service", "usage") if k in t)
        clave += f" «{t.get('name', '')}»"
        conteo[clave] = conteo.get(clave, 0) + 1
    print(f"  {len(lejos)} estaciones de Metro sin vía a menos de {ENGANCHE['METRO']:.0f} m. Vías de OSM junto a ellas:")
    for k, v in sorted(conteo.items(), key=lambda x: -x[1]):
        print(f"    {v:3d} × {k}")
    # Y dónde pone OSM esas mismas estaciones, para ver si la vía falta o la estación está corrida
    nodos_est = [el for el in overpass('(node["railway"="station"]["station"~"subway|light_rail"];'
                                       'node["public_transport"="station"]["subway"="yes"];);out tags center;')
                 if "lat" in el]
    print(f"  {len(nodos_est)} estaciones de Metro en OSM. Distancia a la de red.json (por nombre):")
    for st in lejos:
        nom = normalizar(st["officialName"])
        cand = [el for el in nodos_est if nom and nom in normalizar(el.get("tags", {}).get("name", ""))]
        p0 = (st["coordinates"]["lat"], st["coordinates"]["lng"])
        if cand:
            el = min(cand, key=lambda e: metros(p0, (e["lat"], e["lon"])))
            print(f"    {st['id']:34s} {metros(p0, (el['lat'], el['lon'])):6.0f} m  «{el['tags'].get('name', '')}»")
        else:
            print(f"    {st['id']:34s}  sin estación con ese nombre en OSM")


def diagnosticar(g: Grafo, a, b, enganche: float) -> None:
    """Por qué un tramo de Metro no salió por la vía: estación lejos de la vía o vía partida."""
    comp = g.componentes()
    oa, ob = g.cercanos(a, enganche * 3, 3), g.cercanos(b, enganche * 3, 3)
    def desc(o):
        return ", ".join(f"{d:.0f} m (grupo {comp[n] % 1000})" for d, n in o) or "ninguna vía cerca"
    print(f"    · vía junto a la salida: {desc(oa)} | junto a la llegada: {desc(ob)}")


def unir_tramo(a, b, cuerpo) -> list[tuple[float, float]]:
    """El tramo empieza y termina exactamente en las estaciones."""
    return [a, *cuerpo, b]


def trazar_linea(linea: dict, estaciones: list[dict], grafo: Grafo | None, buses: list[Grafo],
                 tipo: str) -> tuple[list, dict, list]:
    pts_est = [(e["coordinates"]["lat"], e["coordinates"]["lng"]) for e in estaciones]
    puntos: list[tuple[float, float]] = [pts_est[0]]
    paradas = {estaciones[0]["id"]: 0}
    fuentes: list[str] = []
    for i in range(len(pts_est) - 1):
        a, b = pts_est[i], pts_est[i + 1]
        recta = metros(a, b)
        cuerpo, fuente = None, "recta"
        if grafo is not None:
            c = tramo_en_grafo(grafo, a, b, ENGANCHE[tipo])
            if c and largo(c) <= recta * DESVIO_MAX[tipo] + 300:
                cuerpo, fuente = c, "osm-vias"
        if cuerpo is None and tipo == "BUS":
            for g in buses:
                c = tramo_en_grafo(g, a, b, ENGANCHE["BUS"])
                if c and largo(c) <= recta * DESVIO_MAX["BUS"] + 300:
                    cuerpo, fuente = c, "osm-ruta-bus"
                    break
        if cuerpo is None and grafo is not None and tipo == "METRO":
            diagnosticar(grafo, a, b, ENGANCHE[tipo])
        if cuerpo is None and tipo == "BUS":
            r = osrm(a, b)
            if r and largo(r[0]) <= recta * DESVIO_MAX["BUS"] + 400:
                cuerpo, fuente = r[0], r[1]
        # Metro sin vía en OSM: recta entre estaciones. Por calles salía en escalera, y un túnel o un
        # viaducto se parece más a una recta que a las vueltas de un carro
        tramo = unir_tramo(a, b, cuerpo) if cuerpo else [a, b]
        tramo = simplificar(tramo)
        puntos.extend(tramo[1:])
        paradas[estaciones[i + 1]["id"]] = len(puntos) - 1
        fuentes.append(fuente)
        print(f"  {linea['id']:9s} {estaciones[i]['id']:32s} → {estaciones[i + 1]['id']:32s} "
              f"{fuente:13s} recta {recta:6.0f} m · trazo {largo(tramo):6.0f} m")
    return puntos, paradas, fuentes


def estaciones_de(red: dict, linea_id: str) -> list[dict]:
    est = sorted((s for s in red["stations"] if s["lineId"] == linea_id), key=lambda s: s["order"])
    # La 2C sale de María Montez (L2), igual que en el mapa
    if linea_id == "L2C":
        mm = next((s for s in red["stations"] if s["id"] == "L2_MARIA_MONTEZ"), None)
        if mm:
            est = [mm, *est]
    return est


def relaciones_bus(elementos: list[dict]) -> dict[str, list[Grafo]]:
    """Relaciones de autobús de OSM por corredor, con su propio grafo de vías."""
    vias = {el["id"]: el for el in elementos if el.get("type") == "way"}
    por_linea: dict[str, list[Grafo]] = {}
    for el in elementos:
        if el.get("type") != "relation":
            continue
        t = el.get("tags", {})
        texto = " ".join(t.get(k, "") for k in ("name", "ref", "from", "to", "description")).lower()
        for linea_id, claves in CLAVES_BUS.items():
            if any(c in texto for c in claves):
                g = Grafo()
                for m in el.get("members", []):
                    v = vias.get(m.get("ref")) if m.get("type") == "way" else None
                    if v and "geometry" in v and len(v["geometry"]) == len(v.get("nodes", [])):
                        g.agregar_via(v["nodes"], [(p["lat"], p["lon"]) for p in v["geometry"]])
                if g.pos:
                    print(f"  relación OSM {el['id']} «{t.get('name', t.get('ref', ''))}» → {linea_id}")
                    por_linea.setdefault(linea_id, []).append(g)
    return por_linea


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--salida", type=Path, default=SALIDA)
    args = ap.parse_args()
    red = json.loads(RED.read_text(encoding="utf-8"))

    print("Vías de Metro en OSM…")
    # Unión entre paréntesis: sin ella Overpass solo devuelve el resultado de la última sentencia
    rieles = grafo_de_vias(overpass(
        '(way["railway"~"^(subway|light_rail)$"];'
        'way["railway"="construction"]["construction"~"^(subway|light_rail)$"];'
        'way["railway"="rail"]["name"~"Metro|L[ií]nea [12]",i];'
        'relation["route"~"^(subway|light_rail)$"];way(r);'
        ');out body geom;'), puente=40.0)
    grupos = len(set(rieles.componentes().values()))
    print(f"  {len(rieles.pos)} nodos en {grupos} grupos sin conexión entre sí")
    lejos = [st for st in red["stations"] if st["lineId"].startswith("L")
             and not rieles.cercanos((st["coordinates"]["lat"], st["coordinates"]["lng"]), ENGANCHE["METRO"], 1)]
    if lejos:
        try:
            diagnosticar_estaciones(lejos, rieles)
        except Exception as e:  # noqa: BLE001 — el diagnóstico nunca debe frenar la generación
            print(f"  (diagnóstico no disponible: {e})")
    print("Cables del Teleférico en OSM…")
    cables = grafo_de_vias(overpass('way["aerialway"~"^(cable_car|gondola|mixed_lift)$"];out body geom;'))
    print(f"  {len(cables.pos)} nodos")
    print("Rutas de autobús en OSM…")
    buses = relaciones_bus(overpass('relation["type"="route"]["route"~"^(bus|trolleybus)$"];out body;way(r);out body geom;'))

    salida_lineas: dict[str, dict] = {}
    resumen: dict[str, int] = {}
    for linea in red["lines"]:
        est = estaciones_de(red, linea["id"])
        if len(est) < 2:
            continue
        modo = linea["mode"]
        tipo = "METRO" if modo == "METRO" else "TELEFERICO" if modo == "TELEFERICO" else "BUS"
        grafo = rieles if tipo == "METRO" else cables if tipo == "TELEFERICO" else None
        puntos, paradas, fuentes = trazar_linea(linea, est, grafo, buses.get(linea["id"], []), tipo)
        for f in fuentes:
            resumen[f] = resumen.get(f, 0) + 1
        salida_lineas[linea["id"]] = {
            "puntos": [[round(p[0], 6), round(p[1], 6)] for p in puntos],
            "paradas": paradas,
            "fuentes": fuentes,
        }

    doc = {
        "version": 1,
        "generado": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
        "atribucion": "© colaboradores de OpenStreetMap (ODbL). Rutas por calles: OSRM sobre datos de OSM.",
        "licencia": "ODbL 1.0 — https://opendatacommons.org/licenses/odbl/",
        "lineas": salida_lineas,
    }
    args.salida.write_text(json.dumps(doc, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    total = sum(len(v["puntos"]) for v in salida_lineas.values())
    print(f"\nResumen de tramos: {resumen} · {total} puntos · {args.salida.stat().st_size // 1024} KB")
    rectas = resumen.get("recta", 0)
    if rectas:
        print(f"::warning::{rectas} tramos quedaron rectos (sin vía ni calle en OSM)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
