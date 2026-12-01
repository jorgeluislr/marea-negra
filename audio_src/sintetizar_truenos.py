"""Sintetiza tres truenos a `assets/audio/` (cerca, media distancia, lejos), desde el Python de Blender:

    blender --background --factory-startup --python audio_src/sintetizar_truenos.py -- assets/audio

Un trueno es ruido grave: el canal del rayo es una antena de kilómetros, y cada tramo llega al oído
en un momento distinto. Por eso aquí es la suma de muchos estampidos sueltos filtrados, repartidos en
el tiempo, y no una sola explosión. El aire se come los agudos con la distancia: de cerca hay un
restallido seco, de lejos solo queda el retumbo.
"""

import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sintetizar_sfx as s  # noqa: E402

SR = s.SR


def trueno(dur: float, semilla: int, tope_hz: float, restallido: float, estampidos: int) -> np.ndarray:
    rng = s._rng(semilla)
    n = int(dur * SR)
    x = np.zeros(n)
    for k in range(estampidos):
        # Más estampidos al principio; los últimos son los tramos lejanos del canal.
        t0 = dur * 0.72 * rng.beta(1.2, 2.6)
        largo = int(SR * rng.uniform(0.35, 1.6))
        fuerza = rng.uniform(0.3, 1.0) * np.exp(-t0 / (dur * 0.42))
        tr = s.filtra(s.ruido(largo * 2, int(rng.integers(1, 1 << 30))), 18.0, rng.uniform(70.0, tope_hz))[:largo]
        tr *= s._golpe_env(largo, rng.uniform(0.01, 0.12), rng.uniform(0.15, 0.6)) * fuerza
        i = int(t0 * SR)
        e = min(n, i + largo)
        x[i:e] += tr[: e - i]
    if restallido > 0.0:
        largo = int(SR * 0.35)
        c = s.filtra(s.ruido(largo * 2, semilla + 5), 300.0, 5200.0)[:largo] * s._golpe_env(largo, 0.0008, 0.05)
        x[:largo] += c / max(np.max(np.abs(c)), 1e-9) * np.max(np.abs(x)) * restallido
    # Un fundido final para que no se corte.
    x *= np.minimum(1.0, (n - np.arange(n)) / (0.5 * SR))
    return x


def main(destino: str) -> list:
    inf = []
    for i, (dur, tope, rest, est, pico) in enumerate([(7.0, 620.0, 1.1, 34, 0.95), (8.5, 300.0, 0.15, 30, 0.80), (9.0, 150.0, 0.0, 22, 0.62)]):
        izq = trueno(dur, 101 + i * 7, tope, rest, est)
        der = trueno(dur, 101 + i * 7, tope, rest, est) * 0.85 + trueno(dur, 201 + i * 7, tope, 0.0, est // 2) * 0.35
        n = len(izq)
        p = s.norm(np.concatenate([izq, der]), pico)
        inf.append(s.guarda(os.path.join(destino, "trueno_%d.wav" % (i + 1)), [p[:n].copy(), p[n:].copy()]))
    return inf


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    for r in main(args[0]):
        print(r)
