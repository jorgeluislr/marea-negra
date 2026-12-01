"""Pruebas del tipo de costa (`tipos_costa.py`): playa, roca o manglar en sitios conocidos.

    PY="C:/Program Files/Blender Foundation/Blender 5.2/5.2/python/bin/python.exe"
    $PY blender_src/pruebas/test_tipos_costa.py

Lee `fuentes/derivados/tipos_costa.json` (lo escribe `tipos_costa.py`). Los sitios se eligieron por
lo que SON en la realidad (una playa famosa, un acantilado con faro, un manglar protegido), no por
lo que diga OSM; si un sitio cae mal, el fallo es del clasificador o de sus datos. Devuelve 1 si
falla alguna.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import tipos_costa as tc  # noqa: E402

# (nombre, lat, lon, tipo esperado)
# Fuera de la lista, a propósito: Magens Bay (a 1/12 la costa simplificada cierra la bahía y la playa
# del fondo no existe en el juego), el faro de Cabo Rojo (el risco mide decenas de metros entre
# salinas, manglar y playas: a 1/12 son 3 m de juego) y la ciénaga de Zapata (no sé qué hay
# exactamente en ese tramo de la costa sur).
SITIOS = [
    ("Seven Mile Beach, Negril", 18.305, -78.339, "playa"),
    ("Seven Mile Beach, Gran Caimán", 19.340, -81.386, "playa"),
    ("Flamenco, Culebra", 18.331, -65.318, "playa"),
    ("Varadero, Cuba (en el agua, delante)", 23.192, -81.190, "playa"),
    ("Grace Bay, Providenciales", 21.800, -72.195, "playa"),
    ("Acantilados de Negril (West End)", 18.257, -78.374, "roca"),
    ("The Bluff, Caimán Brac (este)", 19.745, -79.730, "roca"),
    ("Isla de Navaza", 18.400, -75.012, "roca"),
    ("Isla de Mona, costa norte", 18.115, -67.905, "roca"),
    ("Acantilados de Guajataca, Puerto Rico", 18.490, -66.955, "roca"),
    ("Bahía de Jobos, Puerto Rico", 17.940, -66.240, "manglar"),
]

# Cada sitio se da en el agua, delante de lo que se busca (en Varadero, la península es tan estrecha
# que desde tierra la costa más cercana era la de la bahía, con manglar).
# La coordenada del sitio no cae justo en la costa simplificada (a veces a 1 km: es de zoom bajo):
# se toma el punto de costa más cercano, a menos de `BUSCA_REAL`, y el reparto en `RADIO_REAL`
# alrededor de él, porque el tipo se decide por tramos de cientos de metros.
BUSCA_REAL = 2000.0
RADIO_REAL = 400.0

# Manglares grandes y conocidos, por CAJA en vez de por un punto: con un punto de memoria caía a
# 1,5 km del manglar (en Caroni, la mitad del manglar está a más de 1,8 km de la costa, ciénaga
# adentro). Se mira la costa del juego que tiene manglar de GMW a menos de `MANGLAR_CERCA_REAL`:
# al menos `MANGLAR_MIN` de ella tiene que salir manglar (la playa de OSM puede ganarle algún trozo).
MANGLARES = [
    ("Pantano de Caroni, Trinidad", (10.50, 10.70, -61.56, -61.40)),
    ("Portland Bight, Jamaica", (17.80, 17.95, -77.25, -76.95)),
    ("Bahía de Jobos, Puerto Rico", (17.90, 17.98, -66.30, -66.15)),
]
MANGLAR_CERCA_REAL = 300.0
MANGLAR_MIN = 0.7


def manglar_en_caja(datos, caja):
    """(trozos de costa junto a manglar de GMW, cuántos de ellos salen manglar)."""
    from scipy.spatial import cKDTree
    la0, la1, lo0, lo1 = caja
    o, e = datos["origen"], datos["escala"]
    gmw = tc.rc.Mosaico(tc.GMW, tc._nombre_gmw, 1, 4)
    la, lo = np.meshgrid(np.arange(la0, la1, 0.001), np.arange(lo0, lo1, 0.001), indexing="ij")
    hay = np.nan_to_num(gmw.muestrear(la, lo)) > 0.5
    x, z = tc.de_lat_lon(la[hay], lo[hay], o, e)
    medio = np.concatenate([(p + np.roll(p, -1, axis=0)) / 2 for p in datos["polis"]])
    cod = "".join(datos["tipo"])
    d, ix = cKDTree(medio).query(np.stack([x, z], axis=1))
    junto = set(ix[d < MANGLAR_CERCA_REAL * e].tolist())
    return len(junto), sum(1 for i in junto if cod[i] == "m")


def correr():
    datos = tc.cargar_resultado()
    fallos, ok = [], 0
    for nombre, lat, lon, esperado in SITIOS:
        costa = tc.costa_cercana(datos, lat, lon, BUSCA_REAL)
        if costa is None:
            fallos.append("%s: no hay costa a menos de %d m" % (nombre, BUSCA_REAL))
            continue
        reparto = tc.reparto_cerca(datos, costa[0], costa[1], RADIO_REAL)
        gana = max(reparto, key=reparto.get)
        texto = ", ".join("%s %d %%" % (k, round(100 * v)) for k, v in sorted(reparto.items()))
        if gana == esperado:
            ok += 1
            print("OK    %s: %s (%s)" % (nombre, gana, texto))
        else:
            fallos.append("%s: sale %s y es %s (%s)" % (nombre, gana, esperado, texto))

    for nombre, caja in MANGLARES:
        n, m = manglar_en_caja(datos, caja)
        if n < 20:
            fallos.append("%s: solo %d trozos de costa junto al manglar" % (nombre, n))
        elif m / n < MANGLAR_MIN:
            fallos.append("%s: la costa junto al manglar sale manglar en %d %% (%d de %d)"
                          % (nombre, round(100 * m / n), m, n))
        else:
            ok += 1
            print("OK    %s: la costa junto al manglar sale manglar en %d %% (%d de %d)"
                  % (nombre, round(100 * m / n), m, n))

    # Ya no es todo playa: cada tipo tiene un trozo apreciable de la costa del Caribe.
    total = tc.reparto_total(datos)
    texto = ", ".join("%s %.1f %%" % (k, 100 * v) for k, v in sorted(total.items()))
    for t in tc.TIPOS:
        if total.get(t, 0.0) < 0.05:
            fallos.append("el tipo %s cubre menos del 5 %% de la costa (%s)" % (t, texto))
    if total.get("playa", 0.0) > 0.8:
        fallos.append("la playa sigue cubriendo más del 80 %% de la costa (%s)" % texto)
    else:
        ok += 1
        print("OK    reparto de la costa: %s" % texto)

    # Por tramos: un tipo no cambia cada pocos metros (a 1/12, 100 m reales son 8 m de juego).
    corto = tc.tramos_cortos(datos, 100.0)
    if corto > 0.02:
        fallos.append("%.1f %% de la costa está en tramos de menos de 100 m reales" % (100 * corto))
    else:
        ok += 1
        print("OK    tramos cortos: %.2f %% de la costa" % (100 * corto))

    for f in fallos:
        print("FALLO " + f)
    print("%d OK, %d fallos" % (ok, len(fallos)))
    return 1 if fallos else 0


if __name__ == "__main__":
    sys.exit(correr())
