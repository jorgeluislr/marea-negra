"""Genera la textura de la espuma del mar: burbujas apiñadas en encaje y hebras, repetible sin costuras.

    blender --background --factory-startup --python blender_src/espuma_textura.py -- <salida.png> [vista.png]

Por qué no una foto: no hay espuma de mar CC0 que valga, y lo que sale de Meshy (texturizando un plano o
de texto a imagen) parecía terrazo o una lámina negra con destellos (13-11-2026). Esto la FABRICA:

- **Dónde hay espuma** (`densidad`): un campo de ruido periódico. Las hebras son las crestas de un ruido
  (`1 − |n|`) estirado a favor del viento (eje X de la imagen) y alabeado por otro, que es el aspecto
  "marmolado" de la espuma vieja; encima, manchas grandes más densas, que es donde rompió hace poco.
- **De qué está hecha**: burbujas de muchos tamaños (radios de 1 a 10 px, más pequeñas que grandes),
  sembradas al azar con más probabilidad donde la densidad es alta. Cada una es un ANILLO claro (la
  película de la burbuja vista de canto) con el interior translúcido y un punto de brillo. Donde se
  tocan, los anillos se suman y se ven los bordes de Plateau, que es lo que hace que una espuma se
  lea como espuma y no como una mancha.
- **Sin costuras por construcción**: todo es periódico en el lienzo. El ruido se filtra en
  frecuencia con la FFT, y las burbujas se estampan convolucionando, también con la FFT, así que una
  burbuja que sale por un borde entra por el otro.

La salida es UN canal (en gris): cuánto tapa la espuma, de 0 (agua) a 1. El color lo pone el shader,
que además decide DÓNDE hay espuma en el mar (viva o vieja); esta imagen solo pone el aspecto.
`vista.png`, si se pide, es la misma espuma sobre agua oscura, para mirarla.
"""

import sys

import bpy
import numpy as np

LADO = 2048
SEMILLA = 20261113

_rng = np.random.default_rng(SEMILLA)
_fx = np.fft.fftfreq(LADO)[None, :]
_fy = np.fft.fftfreq(LADO)[:, None]
_yy, _xx = np.mgrid[0:LADO, 0:LADO].astype(np.float32)


def ruido(largo_px: float, estira: float = 1.0, ancho_banda: float = 0.55) -> np.ndarray:
    """Ruido periódico de media 0 y desviación 1, con su energía en longitudes de onda de `largo_px`.

    `estira` alarga los rasgos a lo largo de X (el viento): su largo en X es `estira` veces el de Y.
    """
    blanco = _rng.standard_normal((LADO, LADO))
    k = np.sqrt((_fx * largo_px * estira) ** 2 + (_fy * largo_px) ** 2)
    filtro = np.exp(-(np.log(np.maximum(k, 1e-9)) ** 2) / (2.0 * ancho_banda ** 2))
    filtro[0, 0] = 0.0
    r = np.real(np.fft.ifft2(np.fft.fft2(blanco) * filtro))
    return (r / r.std()).astype(np.float32)


def muestrear(campo: np.ndarray, dx: np.ndarray, dy: np.ndarray) -> np.ndarray:
    """`campo` leído en (x + dx, y + dy), bilineal y dando la vuelta por los bordes."""
    x = _xx + dx
    y = _yy + dy
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    fx = x - x0
    fy = y - y0
    x0 %= LADO
    y0 %= LADO
    x1 = (x0 + 1) % LADO
    y1 = (y0 + 1) % LADO
    a = campo[y0, x0] * (1 - fx) + campo[y0, x1] * fx
    b = campo[y1, x0] * (1 - fx) + campo[y1, x1] * fx
    return a * (1 - fy) + b * fy


def suave(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def densidad() -> np.ndarray:
    """Dónde hay espuma, de 0 a 1: hebras marmoladas a favor del viento y manchas más densas."""
    # Alabeo: lo que tuerce las hebras para que no sean rectas.
    ax = ruido(520.0) * 45.0
    ay = ruido(520.0) * 45.0
    vena = muestrear(ruido(300.0, estira=4.0), ax, ay)
    hebras = (1.0 - np.abs(vena)) ** 5
    # Hebras finas, más numerosas y más tenues.
    vena2 = muestrear(ruido(110.0, estira=3.5), ax * 0.6, ay * 0.6)
    finas = (1.0 - np.abs(vena2)) ** 6
    manchas = suave(0.7, 2.0, muestrear(ruido(650.0, estira=1.5), ay, ax))
    d = 0.95 * hebras + 0.45 * finas + 0.85 * manchas
    # Huecos: la espuma se rompe en trozos aunque esté en una hebra.
    huecos = suave(-0.9, 0.3, ruido(180.0))
    return np.clip(d * huecos, 0.0, 1.0)


def estampa(radio: float) -> np.ndarray:
    """Una burbuja vista desde arriba, centrada en (0, 0) del lienzo periódico."""
    dx = np.minimum(_xx, LADO - _xx)
    dy = np.minimum(_yy, LADO - _yy)
    sx = np.where(_xx < LADO / 2, _xx, _xx - LADO)
    sy = np.where(_yy < LADO / 2, _yy, _yy - LADO)
    d = np.sqrt(dx * dx + dy * dy)
    ancho = max(0.55, 0.16 * radio)
    anillo = np.exp(-(((d - radio) / ancho) ** 2))
    dentro = 0.22 * suave(radio + 0.5, radio - 1.0, d)
    bx = sx + 0.35 * radio
    by = sy + 0.35 * radio
    brillo = 0.5 * np.exp(-(bx * bx + by * by) / (2.0 * max(0.5, 0.18 * radio) ** 2))
    e = (anillo + dentro + brillo).astype(np.float32)
    # Solo cerca del centro: el resto del lienzo, cero exacto.
    e[d > radio + 4.0 * ancho + 2.0] = 0.0
    return e


def burbujas(dens: np.ndarray) -> np.ndarray:
    """Suma de anillos de burbujas sembradas según la densidad, por tallas."""
    total = np.zeros((LADO, LADO), np.float32)
    radios = np.geomspace(1.0, 10.0, 10)
    for r in radios:
        # Qué parte del área ocupa esta talla donde la espuma es plena. Las pequeñas abundan más; las
        # grandes, solo donde la espuma es densa (exponente más alto).
        relleno = 0.45 * r ** -0.4
        exponente = 1.0 + 1.2 * np.log(r) / np.log(10.0)
        lam = relleno * dens ** exponente / (np.pi * r * r)
        centros = _rng.poisson(lam).astype(np.float32)
        total += np.real(np.fft.ifft2(np.fft.fft2(centros) * np.fft.fft2(estampa(r)))).astype(np.float32)
    return total


def guardar(ruta: str, rgb: np.ndarray) -> None:
    alto, ancho = rgb.shape[:2]
    img = bpy.data.images.new("salida", ancho, alto, alpha=False)
    rgba = np.ones((alto, ancho, 4), np.float32)
    rgba[..., :3] = rgb
    # Blender guarda de abajo arriba: se le da la vuelta para que el PNG salga como se ve aquí.
    img.pixels.foreach_set(rgba[::-1].ravel())
    img.filepath_raw = ruta
    img.file_format = "PNG"
    img.save()


def main() -> None:
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not args:
        raise SystemExit("falta la ruta de salida")
    dens = densidad()
    anillos = burbujas(dens)
    # La película lechosa entre burbujas: la espuma densa es blanca aunque no se distingan burbujas.
    leche = 0.22 * dens ** 2.0
    tapa = 1.0 - np.exp(-1.3 * (anillos + leche))
    tapa = np.clip(tapa, 0.0, 1.0)
    guardar(args[0], np.repeat(tapa[..., None], 3, axis=2))
    print("ESPUMA %s: media %.3f, p50 %.3f, p90 %.3f, más de 0,5: %.1f %%" % (
        args[0], tapa.mean(), np.percentile(tapa, 50), np.percentile(tapa, 90), 100.0 * (tapa > 0.5).mean()))
    if len(args) > 1:
        agua = np.array([0.03, 0.10, 0.13], np.float32)
        blanco = np.array([0.88, 0.93, 0.95], np.float32)
        vista = agua * (1.0 - tapa[..., None]) + blanco * tapa[..., None]
        guardar(args[1], vista)


main()
