"""Altura de la mampostería del fuerte a partir de sus PIEDRAS, marcadas a ojo y ajustadas a la foto.

    blender --background --python blender_src/piedras_mamposteria.py -- [revision]

Con la altura sacada del brillo, el liquen gris de las piedras se confundía con el mortero y el relieve
salía repartido por todo el muro en vez de por piedras (el usuario, 8-11-2026). Aquí cada piedra se da
a mano (centro y semiejes, en px de la original de 1024, que ya se repite sin costura), y su contorno se
ajusta solo: por cada rayo desde el centro se busca, cerca de la elipse marcada, donde la piedra oscura
pasa al mortero claro (lo que más sube el brillo suavizado hacia fuera). Los radios se suavizan entre
rayos vecinos para que el contorno no se enganche en una mancha.

Escribe `fuentes/crudo/materiales/meshy_mamposteria/meshy_mamposteria_altura.jpg`: 0 en el mortero,
subiendo en `CAIDA` px hasta 1 dentro de cada piedra (con el canto redondeado). Con `revision` escribe
además `..._revision.jpg`: la foto con los contornos en rojo, para comprobar el marcado.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import textura_meshy as tm  # noqa: E402

CARPETA = os.path.join(tm.RAIZ, "fuentes", "crudo", "materiales", "meshy_mamposteria")
ORIGEN = os.path.join(CARPETA, "Meshy_AI_colonial_fort_stone_tile.png")
# (centro x, centro y, semieje x, semieje y) en px de la original; las que cruzan el borde llevan el
# centro fuera o cerca de él (la imagen se repite).
PIEDRAS = [
    (295, 135, 120, 85), (600, 132, 185, 88), (915, 150, 105, 88), (60, 150, 62, 88),
    (150, 350, 185, 95), (500, 352, 142, 97), (812, 350, 142, 98),
    (245, 562, 168, 88), (585, 572, 138, 92), (918, 562, 150, 90),
    (88, 772, 168, 92), (430, 772, 128, 92), (757, 772, 155, 92),
    (530, 975, 150, 88), (870, 965, 150, 88), (165, 965, 160, 88),
]
RAYOS = 96
CAIDA = 28.0          # px de la original en que el canto sube del mortero a lo alto de la piedra


def ajustar(lum, p):
    cx, cy, ax, ay = p
    h, w = lum.shape
    ang = np.linspace(0.0, 2.0 * np.pi, RAYOS, endpoint=False)
    radios = np.empty(RAYOS)
    for i, t in enumerate(ang):
        d = np.array([np.cos(t), np.sin(t)])
        r_el = 1.0 / np.sqrt((d[0] / ax) ** 2 + (d[1] / ay) ** 2)
        s = np.linspace(0.6, 1.35, 60) * r_el
        xs = (cx + d[0] * s).round().astype(int) % w
        ys = (cy + d[1] * s).round().astype(int) % h
        perfil = lum[ys, xs]
        sube = np.gradient(perfil)
        # Preferir el borde cerca de la elipse marcada: el marcado manda si la foto duda.
        peso = np.exp(-((s / r_el - 1.0) / 0.25) ** 2)
        radios[i] = s[int(np.argmax(sube * peso))]
    # Suavizado circular: mediana y luego media de vecinos.
    idx = np.arange(RAYOS)
    r = np.array([np.median(radios[(i + np.arange(-3, 4)) % RAYOS]) for i in idx])
    for _ in range(3):
        r = (np.roll(r, 1) + r + np.roll(r, -1)) / 3.0
    return ang, r


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    rgb, _ = tm.leer(ORIGEN)
    h, w = rgb.shape[:2]
    lum = tm.gauss(rgb.mean(axis=2), 4.0)
    yy, xx = np.mgrid[0:h, 0:w]
    altura = np.zeros((h, w))
    borde = np.zeros((h, w), bool)
    for p in PIEDRAS:
        ang, r = ajustar(lum, p)
        cx, cy = p[0], p[1]
        # Coordenadas con vuelta: la diferencia más corta al centro.
        dx = (xx - cx + w / 2) % w - w / 2
        dy = (yy - cy + h / 2) % h - h / 2
        t = np.arctan2(dy, dx) % (2.0 * np.pi)
        rr = np.interp(t, np.append(ang, 2.0 * np.pi), np.append(r, r[0]))
        dentro = rr - np.hypot(dx, dy)          # px hasta el contorno (positivo dentro)
        a = np.clip(dentro / CAIDA, 0.0, 1.0)
        a = np.sin(a * np.pi / 2.0)             # canto redondeado
        altura = np.maximum(altura, a)
        borde |= np.abs(dentro) < 1.5
    tm.guardar(np.stack([altura] * 3, axis=2), os.path.join(CARPETA, "meshy_mamposteria_altura.jpg"))
    if "revision" in args:
        rev = rgb.copy()
        rev[borde] = [1.0, 0.0, 0.0]
        tm.guardar(rev, os.path.join(CARPETA, "meshy_mamposteria_revision.jpg"))
    print("piedras_mamposteria: %d piedras, %.0f %% del muro es piedra" % (len(PIEDRAS), 100.0 * (altura > 0.5).mean()))


if __name__ == "__main__":
    main()
