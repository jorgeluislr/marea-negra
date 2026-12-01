"""La teja árabe de Meshy hecha repetible SIN mezclas: cada junta del dibujo llevada a su sitio.

    blender --background --python blender_src/teja_arabe.py -- [fuerza]

`textura_meshy.py` la hacía repetible mezclándola con su copia desplazada media baldosa: en los bordes
quedaban dos dibujos superpuestos (canales dobles sin el musgo entre ellas y, en la junta, una hilada
más corta; lo vio el usuario el 7-11-2026). La imagen de Meshy ya es casi periódica: 7 canales y 7
hiladas, con el hueco de musgo entre canal y canal y la sombra al pie de cada hilada. Aquí se miden
esas juntas y se deforma la imagen (a trozos lineales, con vuelta) para que caigan EXACTAMENTE en
`FASE + k · lado/7` en los dos ejes, que es donde las esperan el relieve (`KitPoblado.faldon_teja`) y
el solape del shader (`teja_hilada`, `teja_fase`). Las hiladas se miden en cada canal (no van del todo
alineadas de una canal a otra) y se interpolan entre los centros de las canales.

Escribe `fuentes/crudo/materiales/meshy_teja_arabe/meshy_teja_arabe_{diff,nor_gl,arm}_2k.jpg` y las de
1k en `assets/textures/poblados/`, con las normales y el ARM de `textura_meshy.py`.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import textura_meshy as tm  # noqa: E402
from recortar_fondo import _escalar  # noqa: E402

RAIZ = tm.RAIZ
NOMBRE = "meshy_teja_arabe"
ORIGEN = os.path.join(RAIZ, "fuentes", "crudo", "materiales", NOMBRE, "Meshy_AI_terracotta_roof_tile_texture.png")
N = 7
# Junta del dibujo en la imagen (fracción): `KitPoblado.TEJA_FASE` / baldosa de 4 m.
FASE = 0.512 / 4.0
BUSCA = 0.2     # cuánto se aparta como mucho una junta de la regular (fracción del periodo)


def suave(p, r):
    """Media móvil circular de radio r."""
    return sum(np.roll(p, k) for k in range(-r, r + 1)) / (2 * r + 1)


def juntas(perfil, guia=None):
    """Las N juntas (mínimos) de un perfil circular, una por periodo, cerca de `guia` (o de la rejilla
    regular con la fase que mejor casa)."""
    n = perfil.size
    per = n / N
    p = suave(perfil, 4)
    if guia is None:
        # Fase de la rejilla regular: la que da la suma más baja.
        fases = np.arange(int(per))
        suma = [p[((f + np.arange(N) * per).round().astype(int)) % n].sum() for f in fases]
        guia = fases[int(np.argmin(suma))] + np.arange(N) * per
    r = int(per * BUSCA)
    res = []
    for g in guia:
        idx = (int(round(g)) + np.arange(-r, r + 1)) % n
        res.append(int(round(g)) - r + int(np.argmin(p[idx])))
    return np.array(res, float)


def mapa(destino, origen, n):
    """Para cada píxel de salida (0..n-1), la coordenada de origen: a trozos lineales de las juntas
    destino → origen, con vuelta (la junta k+N es la k más una baldosa)."""
    orden = np.argsort(destino % n)
    d = destino[orden] % n
    o = origen[orden]
    o = o + n * np.floor((d - destino[orden]) / n + 0.5)   # mantener el mismo corrimiento que la junta
    d = np.concatenate([d - n, d, d + n])
    o = np.concatenate([o - n, o, o + n])
    return np.interp(np.arange(n) + 0.0, d, o)


def muestrear(img, ys, xs):
    """Bilineal con vuelta en los dos ejes; `ys`, `xs` del tamaño de la salida."""
    h, w = img.shape[:2]
    y0 = np.floor(ys).astype(int)
    x0 = np.floor(xs).astype(int)
    fy = (ys - y0)[..., None]
    fx = (xs - x0)[..., None]
    y0 %= h
    x0 %= w
    y1 = (y0 + 1) % h
    x1 = (x0 + 1) % w
    a = img[y0, x0] * (1 - fx) + img[y0, x1] * fx
    b = img[y1, x0] * (1 - fx) + img[y1, x1] * fx
    return a * (1 - fy) + b * fy


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    fuerza = float(args[0]) if args else 4.0
    rgb, _ = tm.leer(ORIGEN)
    h, w = rgb.shape[:2]
    lum = rgb.mean(axis=2)
    # El musgo, verde y oscuro: más marcado que la luminancia sola.
    musgo = lum + 0.5 * (rgb[..., 1] - rgb[..., 0])
    per_x = w / N
    per_y = h / N
    gx = juntas(musgo.mean(axis=0))
    tx = FASE * w + np.arange(N) * per_x
    # Las juntas medidas se emparejan con las de destino por orden, empezando por la más cercana a la
    # primera de destino.
    gx = np.sort(gx % w)
    k0 = int(np.argmin(np.abs((gx - tx[0] + w / 2) % w - w / 2)))
    gx = np.roll(gx, -k0)
    gx = np.where(gx < gx[0], gx + w, gx)
    print("teja_arabe: canales en", gx.round(1), "→", tx.round(1))
    sx = mapa(tx, gx, w)
    # Hiladas: por canal (la franja central de cada una), cerca de las del conjunto.
    gy_todo = juntas(lum.mean(axis=1))
    gy_todo = np.sort(gy_todo % h)
    ty = FASE * h + np.arange(N) * per_y
    k0 = int(np.argmin(np.abs((gy_todo - ty[0] + h / 2) % h - h / 2)))
    gy_todo = np.roll(gy_todo, -k0)
    gy_todo = np.where(gy_todo < gy_todo[0], gy_todo + h, gy_todo)
    centros = []
    mapas_y = []
    for j in range(N):
        a = gx[j] + 0.25 * (gx[(j + 1) % N] + (w if j == N - 1 else 0) - gx[j])
        b = gx[j] + 0.75 * (gx[(j + 1) % N] + (w if j == N - 1 else 0) - gx[j])
        cols = np.arange(int(a), int(b)) % w
        gy = juntas(lum[:, cols].mean(axis=1), gy_todo)
        print("teja_arabe: canal %d, hiladas en" % j, gy.round(1))
        mapas_y.append(mapa(ty, gy, h))
        centros.append(tx[j] + per_x * 0.5)   # centro de la canal en la salida
    mapas_y = np.array(mapas_y)                # (N, h)
    # Para cada columna de salida, el mapa de hiladas interpolado entre los centros de canal vecinos.
    xs_sal = np.arange(w) + 0.0
    sy = np.empty((h, w))
    c = np.array(centros)
    for x in range(w):
        j = int(np.floor((x - c[0]) / per_x)) % N
        t = ((x - c[j]) % w) / per_x
        sy[:, x] = mapas_y[j] * (1 - t) + mapas_y[(j + 1) % N] * t
    sx2 = np.broadcast_to(sx[None, :], (h, w))
    salida = muestrear(rgb, sy, sx2)
    grande = _escalar(salida, tm.TAM, tm.TAM)
    carpeta = os.path.join(RAIZ, "fuentes", "crudo", "materiales", NOMBRE)
    destino = os.path.join(RAIZ, "assets", "textures", "poblados")
    mapas = {"diff": grande, "nor_gl": tm.normales(grande, fuerza), "arm": tm.arm(grande)}
    for k, img in mapas.items():
        tm.guardar(img, os.path.join(carpeta, "%s_%s_2k.jpg" % (NOMBRE, k)))
        chico = _escalar(img, tm.TAM // 2, tm.TAM // 2)
        if k == "nor_gl":
            chico = chico * 2.0 - 1.0
            chico = chico / np.linalg.norm(chico, axis=2, keepdims=True) * 0.5 + 0.5
        tm.guardar(chico, os.path.join(destino, "%s_%s_1k.jpg" % (NOMBRE, k)))
    print("teja_arabe: escrita (fuerza %.1f)" % fuerza)


if __name__ == "__main__":
    main()
