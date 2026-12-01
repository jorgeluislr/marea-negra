# Hornea el mapa de estrellas y la Vía Láctea en coordenadas ecuatoriales (equirrectangular: columna =
# ascensión recta, fila = distancia al polo norte). Las estrellas brillantes son las reales, porque un
# juego de navegar necesita la Polar, la Osa Mayor, Orión y la Cruz del Sur en su sitio; el resto son
# aleatorias con la ley de magnitudes real (cada magnitud, ~3 veces más estrellas).
#
#   blender --background --factory-startup --python hornear_estrellas.py -- <salida.png>
import bpy, sys, numpy as np

ANCHO, ALTO = 4096, 2048
# Ascensión recta y declinación en grados (J2000), magnitud.
BRILLANTES = [
    (37.95, 89.26, 2.0),                                                     # Polar
    (165.9, 61.75, 1.8), (165.5, 56.38, 2.3), (178.5, 53.69, 2.4), (183.9, 57.03, 3.3),
    (193.5, 55.96, 1.8), (200.98, 54.93, 2.2), (206.9, 49.31, 1.9),          # Osa Mayor
    (88.79, 7.41, 0.5), (78.63, -8.2, 0.1), (81.28, 6.35, 1.6), (86.94, -9.67, 2.1),
    (83.0, -0.3, 2.2), (84.05, -1.2, 1.7), (85.19, -1.94, 1.8),              # Orión
    (186.65, -63.1, 0.8), (191.93, -59.69, 1.3), (187.79, -57.11, 1.6), (183.79, -58.75, 2.8),  # Cruz del Sur
    (101.29, -16.72, -1.5), (95.99, -52.7, -0.7), (213.92, 19.18, -0.1), (279.23, 38.78, 0.0),
    (219.9, -60.83, -0.3), (79.17, 46.0, 0.1), (114.83, 5.22, 0.4), (24.43, -57.24, 0.5),
    (68.98, 16.51, 0.9), (247.35, -26.43, 1.1), (201.3, -11.16, 1.0), (152.09, 11.97, 1.4),
    (113.65, 31.89, 1.6), (116.33, 28.03, 1.1), (297.7, 8.87, 0.8), (310.36, 45.28, 1.3),
    (344.41, -29.62, 1.2), (10.9, 56.54, 2.2), (14.18, 60.72, 2.5), (2.29, 59.15, 2.3),
    (21.45, 60.24, 2.7), (28.6, 63.67, 3.4),                                 # Casiopea
]
rng = np.random.default_rng(1715)
img = np.zeros((ALTO, ANCHO, 3), np.float32)


def pinta(ar, dec, mag, tono):
    br = 10 ** (-0.4 * (mag - 1.0))
    y = (90.0 - dec) / 180.0 * ALTO
    x = (ar / 360.0) % 1.0 * ANCHO
    # La fila de arriba y abajo tiene los píxeles más estrechos: se ensancha para que quede redonda.
    ex = 1.0 / max(np.cos(np.radians(dec)), 0.05)
    rad = 0.7 + 0.1 * max(0.0, 2.5 - mag)
    for j in range(int(y - rad - 1), int(y + rad + 2)):
        for i in range(int(x - rad * ex - 1), int(x + rad * ex + 2)):
            d2 = ((i + .5 - x) / ex) ** 2 + (j + .5 - y) ** 2
            f = np.exp(-d2 / (0.5 * rad * rad))
            if 0 <= j < ALTO:
                img[j, i % ANCHO] += br * f * tono


for ar, dec, mag in BRILLANTES:
    pinta(ar, dec, mag, np.array([1.0, 0.97, 0.92]) if mag > 0.5 else np.array([0.92, 0.95, 1.0]))
for k in range(16000):
    dec = np.degrees(np.arcsin(rng.uniform(-1, 1)))
    ar = rng.uniform(0, 360)
    mag = 6.5 - rng.exponential(0.95)
    if mag < 2.5:
        continue
    t = rng.uniform(0, 1)
    pinta(ar, dec, mag, np.array([1.0, 0.86, 0.72]) * (1 - t) + np.array([0.82, 0.9, 1.0]) * t)

# Vía Láctea: banda en el plano galáctico, ruido de varias escalas y polvo oscuro en el centro.
filas = (np.arange(ALTO) + .5) / ALTO * np.pi
cols = (np.arange(ANCHO) + .5) / ANCHO * 2 * np.pi
S, C = np.meshgrid(np.sin(filas), np.cos(filas), indexing="ij")
Y = np.sin(cols)[None, :]; X = np.cos(cols)[None, :]
ex, ey, ez = S[:, :1] * X, S[:, :1] * Y, C[:, :1] * np.ones_like(X)
# Polo norte galáctico (AR 192,86°, dec 27,13°) y centro (AR 266,4°, dec −29°).
pn = np.array([np.cos(np.radians(27.13)) * np.cos(np.radians(192.86)), np.cos(np.radians(27.13)) * np.sin(np.radians(192.86)), np.sin(np.radians(27.13))])
ce = np.array([np.cos(np.radians(-29.0)) * np.cos(np.radians(266.4)), np.cos(np.radians(-29.0)) * np.sin(np.radians(266.4)), np.sin(np.radians(-29.0))])
b = ex * pn[0] + ey * pn[1] + ez * pn[2]
l = ex * ce[0] + ey * ce[1] + ez * ce[2]


def nube(sigma):
    a = rng.normal(size=(ALTO, ANCHO)).astype(np.float32)
    f = np.fft.rfft2(a)
    ky = np.fft.fftfreq(ALTO)[:, None]; kx = np.fft.rfftfreq(ANCHO)[None, :]
    r = np.fft.irfft2(f * np.exp(-2 * (np.pi * sigma) ** 2 * (kx * kx + ky * ky)), s=a.shape)
    return r / r.std()


cuerpo = 0.5 + 0.28 * nube(70) + 0.16 * nube(24) + 0.08 * nube(8)
banda = np.exp(-(b / 0.12) ** 2) * (0.45 + 0.55 * np.clip(l * 0.5 + 0.5, 0, 1) ** 2)
polvo = 1.0 - 0.75 * np.exp(-(b / 0.035) ** 2) * np.clip(0.5 + 0.5 * nube(40), 0, 1)
via = np.clip(banda * cuerpo * polvo, 0, None) ** 1.5 * 0.008
img += via[..., None] * np.array([0.95, 0.9, 0.85], np.float32)

o = np.zeros((ALTO, ANCHO, 4), np.float32)
o[..., :3] = np.clip(img, 0, 1) ** (1 / 2.2)
o[..., 3] = 1
o = o[::-1]   # Blender guarda la fila 0 abajo
im = bpy.data.images.new("e", ANCHO, ALTO)
im.colorspace_settings.name = "Non-Color"
im.pixels.foreach_set(o.ravel())
im.filepath_raw = sys.argv[sys.argv.index("--") + 1]
im.file_format = "PNG"
im.save()
print("HECHO")
