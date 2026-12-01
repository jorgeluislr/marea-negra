"""Pruebas del perfil de la orilla por tipo de costa en `relieve_caribe.py` (14-11-2026).

    PY="C:/Program Files/Blender Foundation/Blender 5.2/5.2/python/bin/python.exe"
    $PY blender_src/pruebas/test_relieve_costa.py

Genera EN MEMORIA la celda de cada sitio (no escribe nada en `assets/islas/relieve/`) y mide la
altura a lo largo de la normal de la costa. Las cifras esperadas no salen del generador:
- playa: perfil de equilibrio de Dean, h = 0,1 · x^(2/3) (arena fina): 1,4 m a 50 m, 2,2 a 100.
  Con el fondo de antes, en Negril había ~4 m a 20 m de la orilla y la ola cruzaba los bajos en
  menos de una longitud de onda: rompía en una sola línea.
- roca: al pie de un acantilado el agua es honda enseguida (≥ 4 m a 20 m) y la tierra sube ya
  en la orilla, sin playa delante.
- manglar: llanura de fango, somera (≤ 0,6 m a 20 m) y la tierra apenas sobre el agua.
Con el fondo de antes, cualquier costa tenía 1 m a 20 m, 2,5 a 50 y entre 25 y 40 a 100: un
escalón de 25 m bajo el agua a 50 m de la orilla (Negril, Grace Bay, 14-11-2026).
Devuelve 1 si falla alguna.
"""
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import relieve_caribe as rc  # noqa: E402
import tipos_costa as tc  # noqa: E402

ESCALA_VERTICAL = 1.0 / 12.0     # la de `Relieve.escala_vertical`

# (nombre, lat, lon en el agua delante, tipo)
SITIOS = [
    ("Seven Mile Beach, Negril", 18.305, -78.339, "playa"),
    ("Grace Bay, Providenciales", 21.800, -72.195, "playa"),
    ("Isla de Mona, costa norte", 18.115, -67.905, "roca"),
    ("The Bluff, Caimán Brac (este)", 19.745, -79.730, "roca"),
    ("Bahía de Jobos, Puerto Rico", 17.940, -66.240, "manglar"),
]


def dean(x):
    return 0.1 * x ** (2.0 / 3.0)


def perfil(datos, lat, lon):
    """Altura (m de juego) a lo largo de la normal de la costa más cercana: dict distancia → h.

    Distancias positivas mar adentro, negativas tierra adentro.
    """
    o, e = datos["origen"], datos["escala"]
    la, lo = tc.costa_cercana(datos, lat, lon, 2000.0)
    x, z = tc.de_lat_lon(la, lo, o, e)
    c = np.array([float(x), float(z)])
    # La normal: la de la costa densificada en ese punto, hacia el mar.
    mejor = None
    for p in datos["polis"]:
        if (p.min(0) - 50 > c).any() or (p.max(0) + 50 < c).any():
            continue
        medio = (p + np.roll(p, -1, axis=0)) / 2
        dd = np.linalg.norm(medio - c, axis=1)
        i = int(np.argmin(dd))
        if mejor is None or dd[i] < mejor[0]:
            mejor = (dd[i], tc.normales_adentro(p)[i])
    afuera = -mejor[1]
    distancias = [-6.0, -4.0, 10.0, 20.0, 50.0, 100.0, 200.0]
    cache = {}
    out = {}
    for s in distancias:
        q = c + afuera * s
        cx, cz = int(math.floor(q[0] / rc.CELDA)), int(math.floor(q[1] / rc.CELDA))
        if (cx, cz) not in cache:
            g = rc._G
            base, real = rc.alturas_celda(cx, cz, g["polis"], g["a"], g["b"], g["cubos"], g["cotas"],
                                          g["eles"], g["dem"], g.get("tipos"))
            cache[(cx, cz)] = base + real * ESCALA_VERTICAL
        h = cache[(cx, cz)]
        fi = (q[0] - cx * rc.CELDA) / rc.PASO
        fj = (q[1] - cz * rc.CELDA) / rc.PASO
        i0, j0 = int(fi), int(fj)
        u, v = fi - i0, fj - j0
        out[s] = float(h[j0, i0] * (1 - u) * (1 - v) + h[j0, i0 + 1] * u * (1 - v)
                       + h[j0 + 1, i0] * (1 - u) * v + h[j0 + 1, i0 + 1] * u * v)
    return out


def correr():
    rc._iniciar()
    datos = tc.cargar_resultado()
    fallos, ok = [], 0

    def mira(cond, texto):
        nonlocal ok
        if cond:
            ok += 1
            print("OK    " + texto)
        else:
            fallos.append(texto)

    for nombre, lat, lon, tipo in SITIOS:
        h = perfil(datos, lat, lon)
        texto = "  ".join("%+.0f m: %.2f" % (s, v) for s, v in sorted(h.items()))
        print("      %s (%s): %s" % (nombre, tipo, texto))
        if tipo == "playa":
            for s in (50.0, 100.0):
                mira(abs(-h[s] - dean(s)) <= 0.35 * dean(s),
                     "%s: a %d m hay %.2f m de agua (Dean %.2f)" % (nombre, s, -h[s], dean(s)))
            mira(-h[20.0] <= 1.2, "%s: a 20 m hay %.2f m de agua (≤ 1,2)" % (nombre, -h[20.0]))
        elif tipo == "roca":
            mira(-h[20.0] >= 4.0, "%s: a 20 m hay %.2f m de agua (≥ 4)" % (nombre, -h[20.0]))
            mira(h[-4.0] >= 1.5, "%s: a 4 m tierra adentro la tierra está a %.2f m (≥ 1,5)" % (nombre, h[-4.0]))
        else:
            # A 20 m y no más lejos: en Jobos, a 50 m mar adentro la normal ya pisa otro cayo.
            mira(0.0 < -h[20.0] <= 0.6, "%s: a 20 m hay %.2f m de agua (entre 0 y 0,6)" % (nombre, -h[20.0]))
            mira(h[-4.0] <= 0.6, "%s: a 4 m tierra adentro la tierra está a %.2f m (≤ 0,6)" % (nombre, h[-4.0]))

    for f in fallos:
        print("FALLO " + f)
    print("%d OK, %d fallos" % (ok, len(fallos)))
    return 1 if fallos else 0


if __name__ == "__main__":
    sys.exit(correr())
