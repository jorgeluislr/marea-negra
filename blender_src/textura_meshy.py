"""Una textura de superficie de Meshy (corteza, piel) convertida en material como los de Poly Haven.

    blender --background --python blender_src/textura_meshy.py -- <imagen.png> <nombre> [fuerza] [periodica]

Escribe `fuentes/crudo/materiales/<nombre>/<nombre>_diff_2k.jpg` y `<nombre>_nor_gl_2k.jpg`, que es lo que
lee `plantas_comun.fila_corteza`. Meshy no da mapa de normales ni garantiza que la imagen se repita:

- **Repetible**: se mezcla con ella misma desplazada media baldosa, con un peso que vale 0 en los bordes
  de la original y 1 en su centro. Lo que queda en los bordes viene del centro de la copia desplazada, que
  casa consigo mismo al repetir. Pide al prompt "seamless", pero Meshy no lo cumple del todo.
- **`periodica`** (dibujos regulares, como las costillas del cactus): se mide el periodo del dibujo en
  cada eje por autocorrelación, se recorta la imagen a un número entero de periodos y el desplazamiento
  de la mezcla es también un múltiplo del periodo. Con medio lado a secas las areolas salían dobles.
- **Normales** de la luminancia como si fuera altura (las escamas claras sobresalen), en la convención
  OpenGL de Poly Haven y Godot. `fuerza` (por defecto 4) escala la pendiente.

Opciones para las texturas de los poblados (`KitPoblado.TEXTURAS`), que van detrás en cualquier orden:

- **`invertir`**: lo OSCURO sobresale (mampostería de mortero claro: con la luminancia tal cual, el
  mortero salía en relieve y las piedras hundidas).
- **`unica`**: no se hace repetible (la hoja de contraventana se pinta entera sobre cada hoja).
- **`espejo`**: la imagen volteada de izquierda a derecha (la cara de DENTRO de una puerta: vista desde
  dentro, sus goznes caen en el mismo canto que los de fuera).
- **`arm`**: escribe también `<nombre>_arm_2k.jpg` como el de Poly Haven: oclusión en rojo de las
  cavidades (lo más oscuro que su entorno), rugosidad alta en verde, metal 0.
- **`1k=<carpeta>`**: deja además en esa carpeta las tres a 1024 px, `<nombre>_{diff,nor_gl,arm}_1k.jpg`.
- **`altura=<imagen>:<peso>`** (mampostería): suma a la altura del grano la de las PIEDRAS (0 en la
  junta, 1 en la piedra; la hace `piedras_mamposteria.py` con las piedras marcadas a ojo) y oscurece la
  junta en el ARM. Con el grano solo, de cerca no se veía la piedra sobresalir; sacada del brillo, el
  liquen gris se hundía como el mortero (el usuario, 7 y 8-11-2026). Va con `unica`: la imagen de
  Meshy ya se repite y la altura está marcada sobre ella.
"""

import os
import sys

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from recortar_fondo import _escalar  # noqa: E402

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TAM = 2048


def leer(ruta):
    im = bpy.data.images.load(ruta)
    w, h = im.size
    px = np.empty(w * h * 4, np.float32)
    im.pixels.foreach_get(px)
    return np.flipud(px.reshape(h, w, 4))[..., :3], im


def periodo(perfil, minimo=20):
    """El periodo (px) de un perfil 1D: el primer máximo de su autocorrelación pasado `minimo`."""
    x = perfil - perfil.mean()
    f = np.fft.rfft(x, n=2 * x.size)
    ac = np.fft.irfft(f * np.conj(f))[:x.size]
    ac /= max(ac[0], 1e-9)
    return int(minimo + np.argmax(ac[minimo:x.size // 2]))


def recortar_periodos(img):
    """La imagen recortada a un número entero de periodos en cada eje; devuelve también los periodos."""
    lum = img.mean(axis=2)
    px = periodo(lum.mean(axis=0))
    py = periodo(lum.mean(axis=1))
    h, w = img.shape[:2]
    return img[:(h // py) * py, :(w // px) * px], px, py


def repetible(img, paso=None):
    """Mezcla con su copia desplazada media baldosa (o el múltiplo de `paso` = (py, px) más cercano):
    peso 0 en los bordes, 1 en el centro."""
    h, w = img.shape[:2]
    y = np.abs(np.linspace(-1.0, 1.0, h))[:, None]
    x = np.abs(np.linspace(-1.0, 1.0, w))[None, :]
    peso = np.clip(1.0 - np.maximum(x, y), 0.0, 1.0)
    peso = np.clip(peso / 0.35, 0.0, 1.0)[..., None]      # la original manda salvo en una franja del borde
    dy, dx = h // 2, w // 2
    if paso is not None:
        dy = max(1, round(dy / paso[0])) * paso[0]
        dx = max(1, round(dx / paso[1])) * paso[1]
    corrida = np.roll(img, (dy, dx), axis=(0, 1))
    return img * peso + corrida * (1.0 - peso)


def suavizar(a, r, veces):
    for _ in range(veces):
        a = sum(np.roll(a, (dy, dx), axis=(0, 1)) for dy in (-r, 0, r) for dx in (-r, 0, r)) / 9.0
    return a


def arm(rgb, invertir=False, piedra=None):
    """Oclusión de las cavidades (más oscuras que su entorno de ~3 cm) y rugosidad alta. Con `piedra`
    (altura, peso), también la de las juntas: donde la altura de las piedras es 0."""
    lum = rgb.mean(axis=2)
    if invertir:
        lum = lum.max() - lum
    entorno = suavizar(lum, 8, 3)
    hueco = np.clip((entorno - lum) / max(lum.std(), 1e-4), 0.0, None)
    ao = np.clip(1.0 - 0.35 * hueco, 0.45, 1.0)
    if piedra is not None:
        junta = 1.0 - piedra[0]
        ao = np.clip(ao * (1.0 - 0.35 * junta), 0.3, 1.0)
    rug = np.clip(0.82 + 0.12 * (1.0 - ao), 0.0, 1.0)
    return np.stack([ao, rug, np.zeros_like(ao)], axis=2)


def gauss(a, sigma):
    """Desenfoque gaussiano con vuelta (la baldosa se repite), por FFT."""
    h, w = a.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    k = np.exp(-2.0 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    return np.fft.irfft2(np.fft.rfft2(a) * k, s=(h, w))


def normales(rgb, fuerza, invertir=False, piedra=None):
    alt = rgb.mean(axis=2)
    if invertir:
        alt = -alt
    alt = (alt - alt.mean()) / max(alt.std(), 1e-4)
    # Suavizada unos píxeles: la pendiente de píxel a píxel es casi solo ruido de la foto; lo que da relieve
    # son los bordes de las escamas, de varios píxeles.
    base = alt
    for _ in range(3):
        alt = sum(np.roll(alt, (dy, dx), axis=(0, 1)) for dy in (-2, 0, 2) for dx in (-2, 0, 2)) / 9.0
    if piedra is not None:
        alt = alt + piedra[1] * piedra[0]
    # Diferencias centrales con vuelta: la baldosa se repite, el borde también.
    dx = (np.roll(alt, -1, axis=1) - np.roll(alt, 1, axis=1)) * 0.5
    dy = (np.roll(alt, -1, axis=0) - np.roll(alt, 1, axis=0)) * 0.5
    k = fuerza * 2.0
    # Fila 0 arriba: y de la imagen hacia abajo, y verde de OpenGL hacia arriba.
    n = np.stack([-dx * k, dy * k, np.ones_like(alt)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return n * 0.5 + 0.5


def guardar(rgb, ruta):
    h, w = rgb.shape[:2]
    rgba = np.concatenate([rgb, np.ones((h, w, 1), np.float32)], axis=2)
    im = bpy.data.images.new(os.path.basename(ruta), w, h)
    im.pixels.foreach_set(np.flipud(rgba).astype(np.float32).ravel())
    im.filepath_raw = ruta
    im.file_format = "JPEG"
    bpy.context.scene.render.image_settings.quality = 92
    im.save()


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    entrada, nombre = args[0], args[1]
    fuerza = float(args[2]) if len(args) > 2 else 4.0
    rgb, im = leer(entrada)
    paso = None
    if "periodica" in args:
        rgb, px, py = recortar_periodos(rgb)
        h, w = rgb.shape[:2]
        paso = (py * TAM / h, px * TAM / w)
        print("textura_meshy: periodo %d × %d px, recortada a %d × %d" % (px, py, w, h))
    if rgb.shape[:2] != (TAM, TAM):
        rgb = _escalar(rgb, TAM, TAM)
    if paso is not None:
        paso = (int(round(paso[0])), int(round(paso[1])))
    if "unica" not in args:
        rgb = repetible(rgb, paso)
    invertir = "invertir" in args
    piedra = None
    for a in args:
        if a.startswith("altura="):
            ruta, p = a[len("altura="):].rsplit(":", 1)
            mapa, _ = leer(ruta)
            piedra = (_escalar(mapa, TAM, TAM).mean(axis=2), float(p))
    carpeta =os.path.join(RAIZ, "fuentes", "crudo", "materiales", nombre)
    os.makedirs(carpeta, exist_ok=True)
    mapas = {"diff": rgb, "nor_gl": normales(rgb, fuerza, invertir, piedra)}
    if "arm" in args:
        mapas["arm"] = arm(rgb, invertir, piedra)
    for k, img in mapas.items():
        guardar(img, os.path.join(carpeta, "%s_%s_2k.jpg" % (nombre, k)))
    for a in args:
        if a.startswith("1k="):
            destino = a[3:]
            os.makedirs(destino, exist_ok=True)
            for k, img in mapas.items():
                chico = _escalar(img, TAM // 2, TAM // 2)
                if k == "nor_gl":
                    chico = chico * 2.0 - 1.0
                    chico = chico / np.linalg.norm(chico, axis=2, keepdims=True) * 0.5 + 0.5
                guardar(chico, os.path.join(destino, "%s_%s_1k.jpg" % (nombre, k)))
    print("textura_meshy: %s -> %s (%d px, color medio %s)" % (entrada, carpeta, TAM, np.round(rgb.mean(axis=(0, 1)), 3)))


if __name__ == "__main__":
    main()
