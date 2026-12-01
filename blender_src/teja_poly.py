"""La teja de Poly Haven (`clay_roof_tiles_02`) AMPLIADA a la medida del relieve que ya tenemos.

    blender --background --python blender_src/teja_poly.py

El relieve (`KitPoblado.faldon_teja`) pone 7 canales por baldosa de 4 m (57 cm), medidas sobre la de
Meshy. La de Poly Haven tiene 23 columnas de tejas por baldosa de 2,5 m (11 cm). El usuario quiere la
imagen ampliada para que cada columna caiga en una canal (8-11-2026), sin tocar el relieve:

1. Se enderezan las 23 columnas (algo torcidas): en cada banda horizontal se mide la junta entre
   columnas y se deforma a trozos lineales para que caigan a paso fijo.
2. Se toman 7 columnas seguidas y la misma altura (la imagen sale cuadrada: la teja no se deforma) y
   se amplían a la baldosa; las juntas entre columnas quedan en `FASE + k · lado/7`, donde las espera
   el relieve, y la vuelta a lo ancho cae también en una junta.
3. A lo alto, cada columna se corta en dos juntas entre tejas (la sombra al pie de una teja), cerca de
   arriba y de un lado más abajo, y se estira lo poco que falte: al repetirse, la baldosa empalma teja
   con teja en vez de partir una por la mitad.

Color, normales y ARM se deforman con el mismo mapa. Escribe
`assets/textures/poblados/poly_teja_arabe_{diff,nor_gl,arm}_1k.jpg`.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import textura_meshy as tm  # noqa: E402
import teja_arabe as ta  # noqa: E402
from recortar_fondo import _escalar  # noqa: E402

ORIGEN = os.path.join(tm.RAIZ, "fuentes", "crudo", "materiales", "clay_roof_tiles_02")
NOMBRE = "poly_teja_arabe"
COLUMNAS = 23       # de la imagen de Poly Haven
CANALES = 7         # por baldosa del relieve
FASE = 0.128        # junta entre canales en la baldosa (`KitPoblado.TEJA_FASE` / 4 m)
BANDAS = 16
SALIDA = 1024


def minimo_cerca(perfil, g, r):
    n = perfil.size
    idx = (int(round(g)) + np.arange(-r, r + 1)) % n
    return int(round(g)) - r + int(np.argmin(perfil[idx]))


def enderezar(mapas, lum):
    """Las columnas a paso fijo (`tx`); devuelve los mapas enderezados y las juntas."""
    h, w = lum.shape
    per = w / COLUMNAS
    ta.N = COLUMNAS
    g = np.sort(ta.juntas(lum.mean(axis=0)) % w)
    g = np.where(g < g[0], g + w, g)
    tx = g[0] + np.arange(COLUMNAS) * per
    alto = h / BANDAS
    filas_mapa = []
    for b in range(BANDAS):
        p = ta.suave(lum[int(b * alto):int((b + 1) * alto)].mean(axis=0), 2)
        gb = np.array([minimo_cerca(p, x, int(per * 0.3)) for x in tx], float)
        filas_mapa.append(ta.mapa(tx, gb, w))
    filas_mapa = np.array(filas_mapa)
    centros = (np.arange(BANDAS) + 0.5) * alto
    sx = np.empty((h, w))
    for y in range(h):
        j = int(np.floor((y - centros[0]) / alto)) % BANDAS
        t = ((y - centros[j]) % h) / alto
        sx[y] = filas_mapa[j] * (1 - t) + filas_mapa[(j + 1) % BANDAS] * t
    sy = np.broadcast_to(np.arange(h, dtype=float)[:, None], (h, w))
    return {k: ta.muestrear(m, sy, sx) for k, m in mapas.items()}, tx


def main():
    mapas = {}
    for k in ("diff", "nor_gl", "arm"):
        mapas[k], _ = tm.leer(os.path.join(ORIGEN, "clay_roof_tiles_02_%s_2k.jpg" % k))
    lum = mapas["diff"].mean(axis=2)
    h, w = lum.shape
    rectos, tx = enderezar(mapas, lum)
    lum = rectos["diff"].mean(axis=2)
    per = w / COLUMNAS
    lado = CANALES * per                 # px de la imagen enderezada que ocupa la baldosa (cuadrada)
    x0 = tx[0]                           # la primera junta del recorte
    # Salida → origen a lo ancho: la junta k del recorte cae en FASE + k/7 de la baldosa.
    xo = np.arange(SALIDA) + 0.5
    u = ((xo / SALIDA - FASE) % 1.0) * lado
    sx = x0 + u
    columna = np.minimum((u // per).astype(int), CANALES - 1)
    # A lo alto, por columna: de una junta entre tejas cerca de arriba a otra a `lado` más abajo.
    sy_col = []
    for c in range(CANALES):
        a = x0 + c * per
        franja = (np.arange(int(a + per * 0.3), int(a + per * 0.7))) % w
        p = ta.suave(lum[:, franja].mean(axis=1), 3)
        r = int(per * 0.6)
        j0 = minimo_cerca(p, per, r)
        j1 = minimo_cerca(p, j0 + lado, r)
        print("teja_poly: columna %d, de %d a %d px (%.0f %% de estirado)" % (c, j0, j1, 100.0 * ((j1 - j0) / lado - 1.0)))
        sy_col.append(j0 + (np.arange(SALIDA) + 0.5) / SALIDA * (j1 - j0))
    sy_col = np.array(sy_col)
    sy = sy_col[columna].T                # (SALIDA, SALIDA): fila de salida, columna de salida
    sx2 = np.broadcast_to(sx[None, :], (SALIDA, SALIDA))
    destino = os.path.join(tm.RAIZ, "assets", "textures", "poblados")
    for k, img in rectos.items():
        sal = ta.muestrear(img, sy, sx2)
        if k == "nor_gl":
            sal = sal * 2.0 - 1.0
            sal = sal / np.linalg.norm(sal, axis=2, keepdims=True) * 0.5 + 0.5
        tm.guardar(sal, os.path.join(destino, "%s_%s_1k.jpg" % (NOMBRE, k)))
    print("teja_poly: 7 columnas de %.0f px ampliadas a %d px (×%.2f)" % (lado, SALIDA, SALIDA / lado))


if __name__ == "__main__":
    main()
