"""La teja plana de tablas de Meshy (`meshy_tejamanil`) hecha repetible SIN mezclas.

    blender --background --python blender_src/tejamanil.py -- [fuerza]

`textura_meshy.py` la hacía repetible mezclándola con su copia desplazada media baldosa: unas hileras
salían dobles y montadas y las juntas no quedaban rectas (el usuario, 8-11-2026). La imagen de Meshy
tiene unas 7,5 hileras y no se repite en ningún eje. Aquí:

1. Se miden las 8 juntas entre hileras (la sombra con musgo al pie de cada hilera) en bandas de
   columnas y se enderezan: la imagen se deforma en y para que las juntas caigan rectas y a paso fijo,
   7 hileras en la baldosa; la costura de arriba y abajo cae en una junta.
2. A lo ancho, cada hilera se recorta por separado entre dos juntas de tablas (las rendijas verticales)
   a una baldosa de distancia, y se estira lo poco que falte: al repetirse, cada hilera empalma tabla con
   tabla. Las hileras son independientes, así que cada una puede ir corrida. Y se corre, para que las rendijas no
   caigan todas en la misma x.

Escribe `fuentes/crudo/materiales/meshy_tejamanil/meshy_tejamanil_{diff,nor_gl,arm}_2k.jpg` y las de 1k
en `assets/textures/poblados/`. La baldosa es CUADRADA: su lado real lo pone `baldosa_tablilla` del
shader (7 hileras vistas de 15 cm).
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import textura_meshy as tm  # noqa: E402
import teja_arabe as ta  # noqa: E402
from recortar_fondo import _escalar  # noqa: E402

NOMBRE = "meshy_tejamanil"
CARPETA = os.path.join(tm.RAIZ, "fuentes", "crudo", "materiales", NOMBRE)
ORIGEN = os.path.join(CARPETA, "Meshy_AI_wood_shingles_roof_texture.png")
HILERAS = 7
BANDAS = 16
SALIDA = 1024


def minimo_cerca(p, g, r):
    n = p.size
    lo = max(0, int(round(g)) - r)
    hi = min(n - 1, int(round(g)) + r)
    return lo + int(np.argmin(p[lo:hi + 1]))


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    fuerza = float(args[0]) if args else 4.0
    rgb, _ = tm.leer(ORIGEN)
    h, w = rgb.shape[:2]
    lum = rgb.mean(axis=2)
    # 1. Las 8 juntas de toda la imagen (7 hileras enteras dentro) y las de cada banda de columnas.
    ta.N = HILERAS + 1
    g = np.sort(ta.juntas(lum.mean(axis=1)) % h)
    per = (g[-1] - g[0]) / HILERAS
    print("tejamanil: juntas", g, "hilera media %.0f px" % per)
    ancho_banda = w / BANDAS
    mapas = []
    for b in range(BANDAS):
        cols = np.arange(int(b * ancho_banda), int((b + 1) * ancho_banda))
        p = ta.suave(lum[:, cols].mean(axis=1), 3)
        gb = np.array([minimo_cerca(p, x, int(per * 0.3)) for x in g], float)
        mapas.append(np.interp(np.arange(SALIDA) * (HILERAS / SALIDA), np.arange(HILERAS + 1), gb))
    mapas = np.array(mapas)                      # (BANDAS, SALIDA): y de origen para cada y de salida
    centros = (np.arange(BANDAS) + 0.5) * ancho_banda
    # La y de origen de cada columna, interpolada entre los centros de las bandas.
    t = np.clip((np.arange(w) - centros[0]) / ancho_banda, 0, BANDAS - 1)
    j = np.minimum(t.astype(int), BANDAS - 2)
    f = (t - j)[None, :]
    sy = mapas[j].T * (1 - f) + mapas[j + 1].T * f
    sx = np.broadcast_to(np.arange(w, dtype=float)[None, :], (SALIDA, w))
    recto = ta.muestrear(rgb, sy, sx)            # (SALIDA, w): hileras rectas, 7 por baldosa
    # 2. Cada hilera, recortada a lo ancho entre dos rendijas a ~una baldosa de distancia.
    alto_h = SALIDA / HILERAS
    largo = int(round(w * 0.86))
    salida = np.empty((SALIDA, SALIDA, 3))
    for k in range(HILERAS):
        y0 = int(round(k * alto_h))
        y1 = int(round((k + 1) * alto_h))
        p = ta.suave(recto[y0 + (y1 - y0) // 5:y1 - (y1 - y0) // 4].mean(axis=(0, 2)), 1)
        mejor = None
        for a in range(0, w - largo - 30):
            bs = np.arange(a + largo - 25, min(a + largo + 26, w))
            b = bs[int(np.argmin(p[bs]))]
            s = p[a] + p[b]
            if mejor is None or s < mejor[0]:
                mejor = (s, a, b)
        _, a, b = mejor
        xs = a + (np.arange(SALIDA) + 0.5) / SALIDA * (b - a)
        ys = np.arange(y0, y1, dtype=float)
        salida[y0:y1] = ta.muestrear(recto, np.repeat(ys[:, None], SALIDA, 1), np.repeat(xs[None, :], y1 - y0, 0))
        # Corrida, para que las rendijas de las hileras no caigan todas en la misma x (la costura de la
        # baldosa sería una raya de arriba abajo): las de un tejado van alternadas.
        # El borde de la baldosa, en el centro de una tabla (lo más claro de la hilera cerca del corrimiento
        # que toca), no en una rendija.
        q = ta.suave(salida[y0 + (y1 - y0) // 5:y1 - (y1 - y0) // 4].mean(axis=(0, 2)), 6)
        u = int(SALIDA * (1.0 - (k * 0.383 + 0.2) % 1.0))
        cerca = (u + np.arange(-45, 46)) % SALIDA
        u = int(cerca[int(np.argmax(q[cerca]))])
        salida[y0:y1] = np.roll(salida[y0:y1], SALIDA - u, axis=1)
        print("tejamanil: hilera %d de %d a %d px (%.0f %% de estirado)" % (k, a, b, 100.0 * ((b - a) / largo - 1.0)))
    # A 2k con vuelta en los dos ejes (`_escalar` no la da y dejaba un escalón en el borde).
    c = (np.arange(tm.TAM) + 0.5) * SALIDA / tm.TAM - 0.5
    grande = ta.muestrear(salida, np.repeat(c[:, None], tm.TAM, 1), np.repeat(c[None, :], tm.TAM, 0))
    destino = os.path.join(tm.RAIZ, "assets", "textures", "poblados")
    mapas_sal = {"diff": grande, "nor_gl": tm.normales(grande, fuerza), "arm": tm.arm(grande)}
    for k, img in mapas_sal.items():
        tm.guardar(img, os.path.join(CARPETA, "%s_%s_2k.jpg" % (NOMBRE, k)))
        chico = _escalar(img, tm.TAM // 2, tm.TAM // 2)
        if k == "nor_gl":
            chico = chico * 2.0 - 1.0
            chico = chico / np.linalg.norm(chico, axis=2, keepdims=True) * 0.5 + 0.5
        tm.guardar(chico, os.path.join(destino, "%s_%s_1k.jpg" % (NOMBRE, k)))
    print("tejamanil: escrita (fuerza %.1f)" % fuerza)


if __name__ == "__main__":
    main()
