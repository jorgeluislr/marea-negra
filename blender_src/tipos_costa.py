"""Tipo de cada tramo de costa del Caribe: playa, roca o manglar.

    PY="C:/Program Files/Blender Foundation/Blender 5.2/5.2/python/bin/python.exe"
    $PY blender_src/tipos_costa.py                    # clasifica y escribe el resultado
    $PY blender_src/tipos_costa.py fotos              # además, mapas PNG para revisarlo

Hasta el 14-11-2026 toda la costa era playa: `relieve_caribe.py` ponía la misma rampa de arena en
todas partes, y el agua, la tierra y la vegetación la trataban igual. Aquí se decide, por tramos,
qué costa es cada una, para que el relieve (perfil del fondo y de la orilla), el material de la
tierra, la vegetación y el oleaje (rompiente o choque) lean lo mismo.

De dónde sale (el usuario eligió "datos reales + pendiente"):
1. OpenStreetMap, la misma fuente y licencia (ODbL) que las costas: `natural=beach`,
   `natural=cliff` y `wetland=mangrove`, bajados con Overpass a `fuentes/crudo/osm/tipos_costa/`.
   Un tramo de costa a menos de `CERCA` de uno de ellos toma su tipo (el más cercano).
2. Donde OSM no marca nada, la pendiente real de Copernicus tierra adentro: empinada → roca; si no,
   playa.
Luego se quitan los tramos cortos (menos de `TRAMO_MIN` reales): a 1/12 no se verían y harían que
el fondo y la orilla cambiasen a saltos.

Escribe `fuentes/derivados/tipos_costa.json`: por isla (en el orden de `costas_caribe.json`, con su
anillo partido por `densificar` en trozos de `PASO_REAL`), una cadena con una letra por vértice —el
tipo del tramo que va de ese vértice al siguiente— y otra con de dónde salió (`d` dato de OSM o de
Global Mangrove Watch, `p` pendiente).
"""
import json
import math
import os
import sys
import zlib

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import relieve_caribe as rc  # noqa: E402

RAIZ = rc.RAIZ
OSM = os.path.join(RAIZ, "fuentes/crudo/osm/tipos_costa")
RESULTADO = os.path.join(RAIZ, "fuentes/derivados/tipos_costa.json")
FOTOS = os.path.join(RAIZ, "fuentes/fotos_tipos_costa")

TIPOS = ["playa", "roca", "manglar"]
LETRA = {"playa": "p", "roca": "r", "manglar": "m"}
DE_LETRA = {v: k for k, v in LETRA.items()}
ARCHIVO = {"playa": "playas.json", "roca": "acantilados.json", "manglar": "manglares.json"}
# Desempate a igual distancia: el acantilado manda (una playa al pie de un risco sigue siendo risco
# a 1/12), luego el manglar.
PRIORIDAD = {"roca": 0, "manglar": 1, "playa": 2}

# m reales: la costa de `simplified-land-polygons` está simplificada para zoom bajo y se aparta de la
# de detalle de OSM: Seven Mile Beach queda a 115 m, Grace Bay a 164, Zapata a 203 (14-11-2026).
CERCA_REAL = 220.0
GMW = os.path.join(RAIZ, "fuentes/crudo/gmw/caribe")
GMW_RADIOS_REAL = (0.0, 40.0, 80.0, 120.0, 160.0, 220.0)   # anillos en que se busca manglar
GMW_ANGULOS = 9
GMW_FRACCION = 0.3         # parte del medio disco de tierra con manglar para llamarlo manglar

TRAMO_MIN_REAL = 100.0     # m reales: tramos más cortos se funden con el vecino
# m reales: la costa se parte en trozos de como mucho esto antes de clasificar. La simplificada tiene
# tramos de 2 km reales y se clasificaba cada uno por su punto medio (14-11-2026: el de la playa de
# Varadero caía en la punta de la península y salía manglar).
PASO_REAL = 60.0
TIERRA_ADENTRO_REAL = (150.0, 400.0)   # dónde se mide la pendiente, en m reales desde la costa
PENDIENTE_ROCA = 0.07      # subida / distancia por encima de la cual la costa sin dato es roca (Negril, acantilado bajo de ~12 m: 0,082)


def de_lat_lon(lat, lon, origen, escala):
    """Como `Archipielago.de_lat_lon`: equirrectangular centrada en `origen`, m de juego."""
    x = (np.asarray(lon) - origen[1]) * rc.M_POR_GRADO * math.cos(math.radians(origen[0])) * escala
    z = -(np.asarray(lat) - origen[0]) * rc.M_POR_GRADO * escala
    return x, z


# ---------------------------------------------------------------- OSM

def _unir(trozos):
    """Une vías abiertas por sus extremos (los 'outer' de una multipolígono vienen a trozos)."""
    trozos = [list(t) for t in trozos if len(t) >= 2]
    anillos = []
    while trozos:
        actual = trozos.pop()
        cambiado = True
        while cambiado and actual[0] != actual[-1]:
            cambiado = False
            for i, t in enumerate(trozos):
                if t[0] == actual[-1]:
                    actual += t[1:]
                elif t[-1] == actual[-1]:
                    actual += t[::-1][1:]
                elif t[-1] == actual[0]:
                    actual = t[:-1] + actual
                elif t[0] == actual[0]:
                    actual = t[::-1][:-1] + actual
                else:
                    continue
                trozos.pop(i)
                cambiado = True
                break
        anillos.append(actual)
    return anillos


def leer_osm(tipo, origen, escala):
    """Geometrías de un tipo en m de juego: (líneas, anillos cerrados, puntos sueltos)."""
    d = json.load(open(os.path.join(OSM, ARCHIVO[tipo]), encoding="utf-8"))
    lineas, puntos = [], []

    def a_juego(geo):
        geo = [g for g in geo if g]
        if not geo:
            return None
        x, z = de_lat_lon([g["lat"] for g in geo], [g["lon"] for g in geo], origen, escala)
        return np.stack([x, z], axis=1)

    for el in d["elements"]:
        if el["type"] == "node":
            puntos.append((el["lat"], el["lon"]))
        elif el["type"] == "way" and el.get("geometry"):
            lineas.append([(g["lat"], g["lon"]) for g in el["geometry"] if g])
        elif el["type"] == "relation":
            fuera = [[(g["lat"], g["lon"]) for g in m["geometry"] if g]
                     for m in el.get("members", [])
                     if m.get("type") == "way" and m.get("geometry") and m.get("role", "outer") != "inner"]
            lineas.extend(_unir(fuera))
    trazos = [a_juego([{"lat": a, "lon": b} for a, b in l]) for l in lineas]
    trazos = [t for t in trazos if t is not None and len(t) >= 1]
    anillos = [t for t in trazos if len(t) >= 4 and np.allclose(t[0], t[-1])]
    if puntos:
        x, z = de_lat_lon([p[0] for p in puntos], [p[1] for p in puntos], origen, escala)
        puntos = np.stack([x, z], axis=1)
    else:
        puntos = np.zeros((0, 2))
    return trazos, anillos, puntos


def _muestras(trazos, puntos, paso):
    """Puntos cada `paso` m a lo largo de los trazos, más los puntos sueltos."""
    out = [puntos]
    for t in trazos:
        if len(t) == 1:
            out.append(t)
            continue
        a, b = t[:-1], t[1:]
        largo = np.sqrt(((b - a) ** 2).sum(1))
        n = np.maximum(np.ceil(largo / paso).astype(int), 1)
        k = np.repeat(np.arange(len(a)), n)
        f = (np.arange(len(k)) - np.repeat(np.cumsum(n) - n, n)) / n[k]
        out.append(a[k] + (b[k] - a[k]) * f[:, None])
        out.append(t[-1:])
    return np.concatenate(out) if out else np.zeros((0, 2))


def _dentro(px, pz, anillo):
    """Par-impar: qué puntos caen dentro del anillo."""
    a, b = anillo[:-1], anillo[1:]
    den = np.where(np.abs(b[:, 1] - a[:, 1]) < 1e-12, 1e-12, b[:, 1] - a[:, 1])
    cruza = ((a[None, :, 1] > pz[:, None]) != (b[None, :, 1] > pz[:, None]))
    x = a[None, :, 0] + (pz[:, None] - a[None, :, 1]) * (b[None, :, 0] - a[None, :, 0]) / den[None, :]
    return ((cruza & (px[:, None] < x)).sum(1) % 2) == 1


def distancia_a_tipo(vert, tipo, origen, escala):
    """Distancia (m de juego) de cada vértice de costa a lo marcado de ese tipo; 0 si cae dentro."""
    from scipy.spatial import cKDTree
    trazos, anillos, puntos = leer_osm(tipo, origen, escala)
    m = _muestras(trazos, puntos, 1.0)
    if len(m) == 0:
        return np.full(len(vert), np.inf), 0
    d, _ = cKDTree(m).query(vert, k=1, distance_upper_bound=200.0)
    arbol = cKDTree(vert)
    for an in anillos:
        lo, hi = an.min(0), an.max(0)
        centro, radio = (lo + hi) / 2, float(np.linalg.norm(hi - lo)) / 2
        ix = np.array(arbol.query_ball_point(centro, radio), dtype=int)
        if len(ix) == 0:
            continue
        p = vert[ix]
        caja = (p[:, 0] >= lo[0]) & (p[:, 0] <= hi[0]) & (p[:, 1] >= lo[1]) & (p[:, 1] <= hi[1])
        ix, p = ix[caja], p[caja]
        for s in range(0, len(ix), 4096):
            dentro = _dentro(p[s:s + 4096, 0], p[s:s + 4096, 1], an)
            d[ix[s:s + 4096][dentro]] = 0.0
    return d, len(trazos) + len(puntos)


def _nombre_gmw(lat, lon):
    # GMW nombra por la esquina NOROESTE: la tesela de 17-18 N, 67-66 W es N18W067.
    n = lat + 1
    return "GMW_%s%02d%s%03d_2020_v3.tif" % ("N" if n >= 0 else "S", abs(n), "W" if lon < 0 else "E", abs(lon))


def fraccion_gmw(vert, normal, origen, escala):
    """Fracción de manglar (Global Mangrove Watch 2020) en el medio disco de TIERRA (hacia `normal`) de radio `GMW_RADIOS_REAL`.

    OSM marca pocos manglares (en la bahía de Jobos, ninguno; en Zapata, dos); GMW es el mapa
    mundial de manglar por satélite, a 0,8″ (~25 m), CC BY 4.0. Sin tesela no hay manglar. Se pide
    una FRACCIÓN y no "alguno cerca": con "alguno a 220 m" salía manglar en el 57 % de los tramos,
    porque casi toda costa baja del Caribe tiene un manglar detrás de la playa.
    """
    gmw = rc.Mosaico(GMW, _nombre_gmw, 1, 24)
    lat, lon = rc.a_lat_lon(vert[:, 0], vert[:, 1], origen, escala)
    orden = np.argsort(np.floor(np.asarray(lon)) * 100 + np.floor(np.asarray(lat)))
    v, nv = vert[orden], normal[orden]
    giro = np.stack([-nv[:, 1], nv[:, 0]], axis=1)
    hay, n = np.zeros(len(v)), 0
    for r in GMW_RADIOS_REAL:
        angs = [0.0] if r == 0 else np.linspace(-0.5 * math.pi, 0.5 * math.pi, GMW_ANGULOS)
        for a in angs:
            q = v + (nv * math.cos(a) + giro * math.sin(a)) * r * escala
            la, lo = rc.a_lat_lon(q[:, 0], q[:, 1], origen, escala)
            hay += np.nan_to_num(gmw.muestrear(np.asarray(la), np.asarray(lo))) > 0.5
            n += 1
    f = np.zeros(len(vert))
    f[orden] = hay / n
    return f


# ---------------------------------------------------------------- pendiente

def normales_adentro(p):
    """Normal de cada vértice hacia el interior de la isla (en el plano x, z)."""
    a, b = p, np.roll(p, -1, axis=0)
    area2 = float(np.dot(a[:, 0], b[:, 1]) - np.dot(b[:, 0], a[:, 1]))
    t = b - a
    n = np.stack([-t[:, 1], t[:, 0]], axis=1)   # a la izquierda del avance
    if area2 < 0:
        n = -n                                   # recorrida al revés: la izquierda es el mar
    n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    nv = n + np.roll(n, 1, axis=0)
    return nv / np.maximum(np.linalg.norm(nv, axis=1, keepdims=True), 1e-9)


def pendiente_tierra(vert, normal, origen, escala, dem):
    """Mayor subida/distancia de la tierra real a 150 y 400 m reales de la costa (NaN sin mapa)."""
    peor = np.full(len(vert), np.nan)
    for dist in TIERRA_ADENTRO_REAL:
        q = vert + normal * dist * escala
        lat, lon = rc.a_lat_lon(q[:, 0], q[:, 1], origen, escala)
        h = dem.muestrear(np.asarray(lat), np.asarray(lon))
        s = np.maximum(h, 0.0) / dist
        peor = np.where(np.isnan(peor), s, np.fmax(peor, s))
    return peor


# ---------------------------------------------------------------- tramos

def densificar(p, paso):
    """El anillo `p` con vértices añadidos para que ningún tramo pase de `paso` (m de juego).

    Determinista: quien lea `tipos_costa.json` lo rehace igual desde `costas_caribe.json`.
    """
    b = np.roll(p, -1, axis=0)
    n = np.maximum(np.ceil(np.sqrt(((b - p) ** 2).sum(1)) / paso).astype(int), 1)
    k = np.repeat(np.arange(len(p)), n)
    f = (np.arange(len(k)) - np.repeat(np.cumsum(n) - n, n)) / n[k]
    return p[k] + (b[k] - p[k]) * f[:, None]


def _largos(p):
    return np.sqrt(((np.roll(p, -1, axis=0) - p) ** 2).sum(1))


def _tramos(cod):
    """Rachas (inicio, largo en vértices) de una cadena circular de códigos."""
    n = len(cod)
    if n == 0:
        return []
    cambios = [i for i in range(n) if cod[i] != cod[i - 1]]
    if not cambios:
        return [(0, n)]
    return [(c, (cambios[(k + 1) % len(cambios)] - c) % n or n) for k, c in enumerate(cambios)]


def fundir_cortos(cod, largos, minimo):
    """Funde con el vecino más largo cada tramo más corto que `minimo`, del más corto al más largo.

    Sobre la lista de rachas (tipo, metros, vértices) y no sobre la cadena: rehacer las rachas en
    cada fusión tardaba más de 10 min con la costa partida en trozos de 60 m.
    """
    import heapq
    n_total = len(cod)
    tr = _tramos(cod)
    if len(tr) <= 1:
        return list(cod)
    tipo = [cod[i] for i, _ in tr]
    ini = [i for i, _ in tr]
    metros = [float(largos[np.arange(i, i + n) % n_total].sum()) for i, n in tr]
    cuenta = [n for _, n in tr]
    vivo = [True] * len(tr)
    ant = [(j - 1) % len(tr) for j in range(len(tr))]
    sig = [(j + 1) % len(tr) for j in range(len(tr))]
    quedan = len(tr)
    cola = [(metros[j], j) for j in range(len(tr))]
    heapq.heapify(cola)
    while cola and quedan > 1:
        m, j = heapq.heappop(cola)
        if not vivo[j] or m != metros[j]:
            continue
        if m >= minimo:
            break
        a, s = ant[j], sig[j]
        v = a if metros[a] >= metros[s] else s
        if v == s:
            ini[s] = ini[j]          # s empieza ahora donde empezaba j
        metros[v] += metros[j]
        cuenta[v] += cuenta[j]
        vivo[j] = False
        sig[a], ant[s] = s, a
        quedan -= 1
        # Si el otro vecino es del mismo tipo, las dos rachas quedan juntas: una sola.
        o = s if v == a else a
        if quedan > 1 and o != v and tipo[o] == tipo[v]:
            if v == s:
                ini[s] = ini[o]      # o (= a) va delante
            metros[v] += metros[o]
            cuenta[v] += cuenta[o]
            vivo[o] = False
            sig[ant[o]], ant[sig[o]] = sig[o], ant[o]
            quedan -= 1
        heapq.heappush(cola, (metros[v], v))
    out = [None] * n_total
    for j in range(len(tr)):
        if vivo[j]:
            if quedan == 1:
                return [tipo[j]] * n_total
            for k in range(cuenta[j]):
                out[(ini[j] + k) % n_total] = tipo[j]
    assert None not in out
    return out


# ---------------------------------------------------------------- clasificar

_DIAG = {}


def clasificar():
    d, polis, nombres = rc.cargar()
    polis = [densificar(p, PASO_REAL * d["escala"]) for p in polis]
    origen, escala = d["origen"], d["escala"]
    cuenta = np.cumsum([0] + [len(p) for p in polis])
    vert = np.concatenate(polis)
    # El tipo es del TRAMO que sale de cada vértice: se mide en su punto medio.
    medio = np.concatenate([(p + np.roll(p, -1, axis=0)) / 2 for p in polis])
    print("%d islas, %d tramos de costa" % (len(polis), len(vert)), flush=True)

    dist = {}
    for t in TIPOS:
        dist[t], n = distancia_a_tipo(medio, t, origen, escala)
        print("  %s: %d elementos de OSM, %d tramos cerca" % (t, n, int((dist[t] <= CERCA_REAL * escala).sum())),
              flush=True)
    normal = np.concatenate([normales_adentro(p) for p in polis])
    fgmw = fraccion_gmw(medio, normal, origen, escala)
    print("  manglar de GMW: %d tramos" % int((fgmw >= GMW_FRACCION).sum()), flush=True)

    dem = rc.Mosaico(os.path.join(rc.DEM, "copernicus_glo90"), rc._nombre_copernicus, 1, 24)
    # Por longitud para que el mosaico cargue cada tesela una sola vez.
    orden = np.argsort(np.floor(rc.a_lat_lon(medio[:, 0], medio[:, 1], origen, escala)[1]))
    pend = np.full(len(medio), np.nan)
    pend[orden] = pendiente_tierra(medio[orden], normal[orden], origen, escala, dem)

    cerca = CERCA_REAL * escala
    codigos, fuentes = [], []
    for k in range(len(polis)):
        s = slice(cuenta[k], cuenta[k + 1])
        cod, fue = [], []
        for i in range(cuenta[k], cuenta[k + 1]):
            # Acantilado y playa marcados en OSM mandan (el más cercano); el manglar después, porque
            # suele estar DETRÁS de la playa y a 1/12 la costa no separa una cosa de otra.
            mejor = min(("roca", "playa"), key=lambda t: (dist[t][i], PRIORIDAD[t]))
            if dist[mejor][i] <= cerca:
                cod.append(LETRA[mejor])
                fue.append("d")
            elif dist["manglar"][i] <= cerca or fgmw[i] >= GMW_FRACCION:
                cod.append("m")
                fue.append("d")
            else:
                roca = not np.isnan(pend[i]) and pend[i] > PENDIENTE_ROCA
                cod.append("r" if roca else "p")
                fue.append("p")
        cod = fundir_cortos(cod, _largos(polis[k]), TRAMO_MIN_REAL * escala)
        codigos.append("".join(cod))
        fuentes.append("".join(fue))
        del s
    _DIAG.update(medio=medio, dist=dist, pend=pend, fgmw=fgmw)
    out = {"tipos": TIPOS, "letras": LETRA, "origen": origen, "escala": escala,
           "fuente": "© OpenStreetMap contributors, ODbL (natural=beach, natural=cliff, wetland=mangrove)"
                     " + pendiente de Copernicus GLO-90",
           "islas": [{"nombre": n, "tipo": c, "de": f} for n, c, f in zip(nombres, codigos, fuentes)]}
    json.dump(out, open(RESULTADO, "w", encoding="utf-8"), ensure_ascii=False)
    return out


# ---------------------------------------------------------------- lectura y medidas (pruebas)

def cargar_resultado():
    d, polis, _ = rc.cargar()
    polis = [densificar(p, PASO_REAL * d["escala"]) for p in polis]
    r = json.load(open(RESULTADO, encoding="utf-8"))
    assert len(r["islas"]) == len(polis)
    return {"origen": d["origen"], "escala": d["escala"], "polis": polis,
            "tipo": [i["tipo"] for i in r["islas"]], "de": [i["de"] for i in r["islas"]]}


def costa_cercana(datos, lat, lon, busca_real):
    """(lat, lon) del punto de costa más cercano al sitio, o None si está a más de `busca_real`."""
    o, e = datos["origen"], datos["escala"]
    x, z = de_lat_lon(lat, lon, o, e)
    c = np.array([float(x), float(z)])
    mejor, punto = busca_real * e, None
    for p in datos["polis"]:
        if (p.min(0) - mejor > c).any() or (p.max(0) + mejor < c).any():
            continue
        medio = (p + np.roll(p, -1, axis=0)) / 2
        dd = np.linalg.norm(medio - c, axis=1)
        i = int(np.argmin(dd))
        if dd[i] < mejor:
            mejor, punto = float(dd[i]), medio[i]
    if punto is None:
        return None
    la, lo = rc.a_lat_lon(np.array([punto[0]]), np.array([punto[1]]), o, e)
    return float(la[0]), float(lo[0])


def reparto_cerca(datos, lat, lon, radio_real):
    """Fracción de cada tipo (por longitud) en la costa a menos de `radio_real` del sitio."""
    x, z = de_lat_lon(lat, lon, datos["origen"], datos["escala"])
    c = np.array([float(x), float(z)])
    r = radio_real * datos["escala"]
    suma = {}
    for p, cod in zip(datos["polis"], datos["tipo"]):
        if (p.min(0) - r > c).any() or (p.max(0) + r < c).any():
            continue
        medio = (p + np.roll(p, -1, axis=0)) / 2
        largo = _largos(p)
        cerca = np.linalg.norm(medio - c, axis=1) <= r
        for i in np.nonzero(cerca)[0]:
            t = DE_LETRA[cod[i]]
            suma[t] = suma.get(t, 0.0) + largo[i]
    total = sum(suma.values())
    return {k: v / total for k, v in suma.items()} if total > 0 else {}


def reparto_total(datos):
    suma = {}
    for p, cod in zip(datos["polis"], datos["tipo"]):
        largo = _largos(p)
        for l in set(cod):
            m = np.array([c == l for c in cod])
            suma[DE_LETRA[l]] = suma.get(DE_LETRA[l], 0.0) + float(largo[m].sum())
    total = sum(suma.values())
    return {k: v / total for k, v in suma.items()}


def tramos_cortos(datos, minimo_real):
    """Fracción de la costa (por longitud) en tramos más cortos que `minimo_real`."""
    minimo = minimo_real * datos["escala"]
    corto = total = 0.0
    for p, cod in zip(datos["polis"], datos["tipo"]):
        largo = _largos(p)
        total += float(largo.sum())
        tr = _tramos(cod)
        if len(tr) <= 1:
            continue
        for i, n in tr:
            m = sum(largo[(i + k) % len(cod)] for k in range(n))
            if m < minimo:
                corto += m
    return corto / total


# ---------------------------------------------------------------- fotos

COLOR = {"p": (236, 200, 90), "r": (150, 70, 60), "m": (40, 150, 70)}


def _png(ruta, img):
    alto, ancho, _ = img.shape
    crudo = b"".join(b"\x00" + img[j].tobytes() for j in range(alto))

    def trozo(tipo, datos):
        c = tipo + datos
        return len(datos).to_bytes(4, "big") + c + (zlib.crc32(c) & 0xFFFFFFFF).to_bytes(4, "big")

    with open(ruta, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(trozo(b"IHDR", ancho.to_bytes(4, "big") + alto.to_bytes(4, "big") + bytes([8, 2, 0, 0, 0])))
        f.write(trozo(b"IDAT", zlib.compress(crudo, 6)))
        f.write(trozo(b"IEND", b""))


def foto(datos, nombre, lat0, lat1, lon0, lon1, ancho=1800, grueso=2):
    """Mapa de la caja: tierra gris, costa coloreada por tipo (playa amarilla, roca roja, manglar verde)."""
    o, e = datos["origen"], datos["escala"]
    x0, z1 = de_lat_lon(lat0, lon0, o, e)
    x1, z0 = de_lat_lon(lat1, lon1, o, e)
    x0, x1, z0, z1 = float(x0), float(x1), float(z0), float(z1)
    m_px = (x1 - x0) / ancho
    alto = int(math.ceil((z1 - z0) / m_px))
    img = np.zeros((alto, ancho, 3), dtype=np.uint8)
    img[:] = (28, 52, 80)
    zs = z0 + (np.arange(alto) + 0.5) * m_px
    xs = x0 + (np.arange(ancho) + 0.5) * m_px
    for p, cod in zip(datos["polis"], datos["tipo"]):
        if p[:, 0].max() < x0 or p[:, 0].min() > x1 or p[:, 1].max() < z0 or p[:, 1].min() > z1:
            continue
        a, b = p, np.roll(p, -1, axis=0)
        for j in np.nonzero((zs >= p[:, 1].min()) & (zs <= p[:, 1].max()))[0]:
            z = zs[j]
            cruza = (a[:, 1] > z) != (b[:, 1] > z)
            if not cruza.any():
                continue
            aa, bb = a[cruza], b[cruza]
            cx = np.sort(aa[:, 0] + (z - aa[:, 1]) * (bb[:, 0] - aa[:, 0]) / (bb[:, 1] - aa[:, 1]))
            for i in range(0, len(cx) - 1, 2):
                img[j, (xs >= cx[i]) & (xs < cx[i + 1])] = (110, 110, 105)
    for p, cod in zip(datos["polis"], datos["tipo"]):
        if p[:, 0].max() < x0 or p[:, 0].min() > x1 or p[:, 1].max() < z0 or p[:, 1].min() > z1:
            continue
        a, b = p, np.roll(p, -1, axis=0)
        largo = np.sqrt(((b - a) ** 2).sum(1))
        for i in range(len(p)):
            n = max(int(largo[i] / m_px * 2), 1)
            f = np.arange(n + 1) / n
            q = a[i] + (b[i] - a[i]) * f[:, None]
            u = ((q[:, 0] - x0) / m_px).astype(int)
            v = ((q[:, 1] - z0) / m_px).astype(int)
            for du in range(-grueso + 1, grueso):
                for dv in range(-grueso + 1, grueso):
                    uu, vv = u + du, v + dv
                    ok = (uu >= 0) & (uu < ancho) & (vv >= 0) & (vv < alto)
                    img[vv[ok], uu[ok]] = COLOR[cod[i]]
    os.makedirs(FOTOS, exist_ok=True)
    ruta = os.path.join(FOTOS, nombre + ".png")
    _png(ruta, img)
    return ruta


ZONAS = {
    "jamaica": (17.65, 18.60, -78.45, -76.15),
    "puerto_rico_virgenes": (17.85, 18.60, -67.35, -64.30),
    "cuba_occidente": (21.40, 23.30, -84.10, -80.40),
    "negril": (18.20, 18.42, -78.42, -78.25),
    "saint_thomas_john": (18.28, 18.40, -65.05, -64.65),
}


if __name__ == "__main__":
    clasificar()
    if len(sys.argv) > 1 and sys.argv[1] == "fotos":
        datos = cargar_resultado()
        for nombre, caja in ZONAS.items():
            print(foto(datos, nombre, *caja))
