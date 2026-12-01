"""La banda de bocas de teja árabe del alero, a partir de UNA boca de Meshy con el fondo quitado.

    blender --background --python blender_src/testa_teja.py -- <boca.png> <carpeta de salida>

Escribe `meshy_testa_teja_{diff,nor_gl,arm}_1k.jpg`: UN periodo de canal (`KitPoblado.TEJA_CANAL` de
ancho) que se repite a lo ancho, y de alto `ALTO` m desde `BAJO` (por debajo del faldón) hasta lo alto
de la cobija. En el alero de la teja árabe se ven dos hileras:

- la COBIJA, boca abajo (∩), centrada en la canal del relieve y apoyada en el faldón;
- la CANAL, boca arriba (∪, la misma imagen volteada), centrada en el hueco entre cobijas y subida lo
  justo para que sus brazos toquen las patas de las cobijas (sin hueco transparente entre las dos).

La transparencia va como MÁSCARA en el azul del ARM (el metal no se usa): así la pila de texturas del
kit no cambia de formato. Donde no hay teja el color es el medio de la teja, para que los mipmaps no
oscurezcan el borde.
"""

import os
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recortar_fondo import _escalar  # noqa: E402
from textura_meshy import guardar, normales  # noqa: E402

TAM = 1024
# Medidas en m; deben casar con KitPoblado (TEJA_CANAL, TEJA_SEMIEJE, TEJA_ESCALON y TESTA_*).
CANAL = 0.570
COBIJA = (0.52, 0.19)        # ancho y alto de la cobija: los de la elipse de la canal (0,25 × 0,18) y un pelo más
CANAL_TEJA = (0.50, 0.14)    # ancho y alto de la canal boca arriba


def leer(ruta):
    im = bpy.data.images.load(ruta)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return np.flipud(px.reshape(h, w, 4))


def recortar(img):
    a = img[..., 3] > 0.5
    ys, xs = np.where(a)
    return img[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def pegar(lienzo, pieza, x_centro, y_arriba):
    """Pega `pieza` (RGBA) encima, con el centro en la columna `x_centro` (con vuelta a lo ancho)."""
    h, w = pieza.shape[:2]
    for x0 in (x_centro - w // 2 - TAM, x_centro - w // 2, x_centro - w // 2 + TAM):
        for j in range(h):
            y = y_arriba + j
            if y < 0 or y >= TAM:
                continue
            xs = np.arange(w) + x0
            ok = (xs >= 0) & (xs < TAM)
            if not ok.any():
                continue
            src = pieza[j, ok]
            dst = lienzo[y, xs[ok]]
            al = src[:, 3:4]
            dst[:, :3] = src[:, :3] * al + dst[:, :3] * (1.0 - al)
            dst[:, 3:4] = al + dst[:, 3:4] * (1.0 - al)
            lienzo[y, xs[ok]] = dst


def mascara(img):
    return img[..., 3] > 0.5


def subida_que_toca(boca):
    """Lo alto de la canal sobre el faldón (m) con el que sus brazos TOCAN las patas de las cobijas
    vecinas, sin solaparse: se sube la canal de píxel en píxel hasta la primera fila en que las dos
    siluetas se tocan (a la escala real, píxeles cuadrados)."""
    s = TAM / CANAL
    cob = mascara(_escalar(boca, int(COBIJA[0] * s), int(COBIJA[1] * s)))
    can = mascara(_escalar(np.flipud(boca), int(CANAL_TEJA[0] * s), int(CANAL_TEJA[1] * s)))
    alto = int(0.6 * s)
    fila_faldon = cob.shape[0]
    lienzo_cob = np.zeros((alto, TAM), bool)
    x0 = TAM // 2 - cob.shape[1] // 2
    lienzo_cob[:cob.shape[0], x0:x0 + cob.shape[1]] = cob
    for arriba in range(fila_faldon, -1, -1):
        lienzo_can = np.zeros((alto, TAM), bool)
        w = can.shape[1]
        cols = (np.arange(w) - w // 2) % TAM
        filas = slice(arriba, min(alto, arriba + can.shape[0]))
        lienzo_can[filas][:, cols] = can[:filas.stop - arriba]
        if (lienzo_can & lienzo_cob).any():
            return (fila_faldon - arriba) / s
    return 0.0


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    boca = recortar(leer(args[0]))
    destino = args[1]
    # La canal, en el hueco entre cobijas, se sube solo lo justo para tocar sus patas (el usuario,
    # 7-11-2026: ni hueco transparente entre las dos ni colocarlas de otra manera).
    h_top = subida_que_toca(boca)
    bajo = h_top - CANAL_TEJA[1]
    alto = COBIJA[1] - bajo
    px_x = TAM / CANAL
    px_y = TAM / alto
    lienzo = np.zeros((TAM, TAM, 4), np.float32)
    # Canal boca arriba (detrás): la boca volteada, centrada en el hueco (columna 0, con vuelta).
    cw, ch = int(CANAL_TEJA[0] * px_x), int(CANAL_TEJA[1] * px_y)
    canal = _escalar(np.flipud(boca), cw, ch)
    canal[..., :3] *= 0.8  # algo en sombra: queda bajo las cobijas
    pegar(lienzo, canal, 0, int((COBIJA[1] - h_top) * px_y))
    # Cobija boca abajo (delante), centrada en la canal del relieve y con la base en el faldón.
    bw, bh = int(COBIJA[0] * px_x), int(COBIJA[1] * px_y)
    pegar(lienzo, _escalar(boca, bw, bh), TAM // 2, 0)
    alfa = np.clip(lienzo[..., 3], 0.0, 1.0)
    lleno = alfa > 0.5
    media = lienzo[lleno][:, :3].mean(axis=0)
    rgb = np.where(lleno[..., None], lienzo[..., :3] / np.maximum(alfa[..., None], 1e-3), media)
    rgb = np.clip(rgb, 0.0, 1.0)
    os.makedirs(destino, exist_ok=True)
    base = os.path.join(destino, "meshy_testa_teja_%s_1k.jpg")
    guardar(rgb, base % "diff")
    guardar(normales(rgb, 2.0), base % "nor_gl")
    arm = np.stack([np.where(lleno, 1.0, 0.6), np.full(alfa.shape, 0.85), alfa], axis=2)
    guardar(arm, base % "arm")
    print("testa_teja: canal %.3f m sobre el faldón -> TESTA_BAJO %.3f, TESTA_ALTO %.3f (KitPoblado)" % (h_top, bajo, alto))

if __name__ == "__main__":
    main()
