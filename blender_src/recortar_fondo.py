"""Quita el fondo blanco liso de una imagen de Meshy y la encaja, con el pie abajo, en un lienzo.

    blender --background --python blender_src/recortar_fondo.py -- <entrada.png> <salida.png> [ancho alto|auto]

Con `alto` = `auto` el lienzo toma la proporción de la PROPIA planta (ancho fijo, sin margen): es la
que debe tener su plano de impostor, `Vegetacion.ANCHO / ALTO`, que se escribe con el número que
imprime. Si no coinciden, el impostor sale estirado.

Para los impostores de `Vegetacion`: Meshy no entrega transparencia, así que se piden sobre blanco
(`fuentes/prompts_meshy.md`) y aquí se recortan. El lienzo es una columna del atlas de impostores
(por defecto 512 × 1024); la planta se escala para caber entera, centrada en horizontal y con su
pie en el borde de abajo, que es donde el impostor tiene el origen.

- **Alfa por la distancia al blanco**: lo que tiene algún canal por debajo de ~0,8 es planta, lo que
  pasa de ~0,93 en los tres es fondo, y entre medias se funde.
- **Sin ribete**: en el borde fundido el color se limpia del blanco que lleva mezclado
  (c = (c_visto − (1 − a)) / a); si no, la planta sale con un halo claro.
- **Solo el fondo que toca el borde de la imagen**: un tronco pálido o un brillo dentro de la planta
  no se vacía, porque no está conectado con el exterior.
- **Si la imagen ya trae transparencia** (la herramienta de quitar fondos de Meshy), se usa la suya
  y no se calcula nada: solo el recorte, el encaje y el borde limpio.
- Lo transparente toma el color medio de la planta, para que el mipmap no oscurezca ni aclare el
  contorno.
"""

import sys

import bpy
import numpy as np

BLANCO_FONDO = 0.93
BLANCO_PLANTA = 0.80
BLANCO_PURO = 0.95


def _conectado_al_borde(fondo):
    """Máscara de los píxeles de `fondo` unidos al borde (relleno por inundación, iterativo)."""
    h, w = fondo.shape
    vis = np.zeros_like(fondo)
    vis[0, :] = fondo[0, :]
    vis[-1, :] = fondo[-1, :]
    vis[:, 0] = fondo[:, 0]
    vis[:, -1] = fondo[:, -1]
    while True:
        n = vis.copy()
        n[1:, :] |= vis[:-1, :]
        n[:-1, :] |= vis[1:, :]
        n[:, 1:] |= vis[:, :-1]
        n[:, :-1] |= vis[:, 1:]
        n &= fondo
        if (n == vis).all():
            return vis
        vis = n


def _escalar(img, w, h):
    """Escala por promedio de cajas (reducción) con un paso bilineal previo: suficiente aquí."""
    ih, iw = img.shape[:2]
    ys = (np.arange(h) + 0.5) * ih / h - 0.5
    xs = (np.arange(w) + 0.5) * iw / w - 0.5
    y0 = np.clip(np.floor(ys).astype(int), 0, ih - 1)
    x0 = np.clip(np.floor(xs).astype(int), 0, iw - 1)
    y1 = np.clip(y0 + 1, 0, ih - 1)
    x1 = np.clip(x0 + 1, 0, iw - 1)
    fy = np.clip(ys - y0, 0, 1)[:, None, None]
    fx = np.clip(xs - x0, 0, 1)[None, :, None]
    a = img[y0][:, x0] * (1 - fx) + img[y0][:, x1] * fx
    b = img[y1][:, x0] * (1 - fx) + img[y1][:, x1] * fx
    return a * (1 - fy) + b * fy


def quitar_fondo(px):
    """(color limpio, alfa, si el alfa venía en la imagen) de una imagen RGBA en flotante. Si no trae
    transparencia, el alfa sale de la distancia al blanco del fondo unido al borde."""
    rgb = px[..., :3]
    if (px[..., 3] < 0.5).mean() > 0.01:
        return rgb, px[..., 3], True
    minimo = rgb.min(axis=2)
    alfa = np.clip((BLANCO_FONDO - minimo) / (BLANCO_FONDO - BLANCO_PLANTA), 0.0, 1.0)
    # Lo claro DENTRO de la planta se queda opaco: solo se vacía el fondo unido al borde.
    # Y los huecos ENCERRADOS entre hojas que son blanco puro: la corteza más clara no llega.
    exterior = _conectado_al_borde(minimo > BLANCO_PLANTA) | (minimo > BLANCO_PURO)
    alfa = np.where(exterior, alfa, 1.0)
    # Quitar el blanco mezclado en el borde fundido.
    a3 = np.maximum(alfa, 1e-3)[..., None]
    return np.clip((rgb - (1.0 - a3)) / a3, 0.0, 1.0), alfa, False


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    entrada, salida = args[0], args[1]
    ancho = int(args[2]) if len(args) > 2 else 512
    alto = args[3] if len(args) > 3 else "1024"
    im = bpy.data.images.load(entrada)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    px = np.flipud(px.reshape(h, w, 4))             # fila 0 arriba
    limpio, alfa, propia = quitar_fondo(px)
    # Recorte a la planta y encaje con el pie abajo.
    ys, xs = np.nonzero(alfa > 0.5)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    planta = np.concatenate([limpio, alfa[..., None]], axis=2)[y0:y1, x0:x1]
    ph, pw = planta.shape[:2]
    alto = int(round(ancho * ph / pw)) if alto == "auto" else int(alto)
    esc = min(ancho / pw, alto / ph)
    nw, nh = max(1, int(round(pw * esc))), max(1, int(round(ph * esc)))
    # Premultiplicar para escalar sin que el fondo tiña el borde, y deshacerlo después.
    pre = planta.copy()
    pre[..., :3] *= pre[..., 3:4]
    pre = _escalar(pre, nw, nh)
    a = pre[..., 3:4]
    pre[..., :3] = np.where(a > 1e-4, pre[..., :3] / np.maximum(a, 1e-4), 0.0)
    lienzo = np.zeros((alto, ancho, 4), np.float32)
    ox = (ancho - nw) // 2
    lienzo[alto - nh:, ox:ox + nw] = pre
    opaco = lienzo[..., 3] > 0.5
    media = lienzo[opaco][:, :3].mean(axis=0)
    lienzo[~opaco, :3] = media
    out = bpy.data.images.new("recorte", ancho, alto, alpha=True)
    out.pixels.foreach_set(np.flipud(lienzo).ravel())
    out.filepath_raw = salida
    out.file_format = "PNG"
    out.save()
    print("recortar_fondo: %s -> %s (%d x %d, planta %d x %d, proporción %.3f, opaco %.2f, alfa %s)"
          % (entrada, salida, ancho, alto, nw, nh, pw / ph, opaco.mean(), "suya" if propia else "por el blanco"))


if __name__ == "__main__":
    main()
