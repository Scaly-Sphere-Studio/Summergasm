"""Placeholder sounds of the dishes minigame (lua/dishes/sounds.lua).

Synthesized (numpy), written as 16-bit mono WAV into
resources/assets/dishes/sounds/ (run from the repository's root):

    python utils/dishes_sounds.py

Replace any file with a real sound of the same name (WAV, OGG, MP3...: the
names are in lua/dishes/config.lua's `sounds`). Grains (scrub, spray, towel,
pop) are short: the game plays them one after the other while the action
lasts, a random variant each time.
"""
import os
import wave

import numpy as np

RATE = 44100
OUT = os.path.join("resources", "assets", "dishes", "sounds")
rng = np.random.default_rng(7)


def t_of(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def envelope(n, attack, release, curve=2.0):
    """Linear attack, then a decay to 0 over the rest (a power curve)."""
    e = np.ones(n)
    a = max(1, int(RATE * attack))
    e[:a] = np.linspace(0, 1, a)
    r = max(1, min(n - a, int(RATE * release)))
    e[n - r:] *= np.linspace(1, 0, r) ** curve
    return e


def lowpass(x, cutoff):
    """One pole low pass (cutoff in Hz)."""
    k = np.exp(-2 * np.pi * cutoff / RATE)
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - k) * v + k * acc
        y[i] = acc
    return y


def highpass(x, cutoff):
    return x - lowpass(x, cutoff)


def bandpass(x, low, high):
    return lowpass(highpass(x, low), high)


def normalize(x, peak=0.8):
    m = np.max(np.abs(x))
    return x if m == 0 else x / m * peak


def write(name, x, peak=0.8):
    x = normalize(x, peak)
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())
    print("wrote", path, f"{len(x) / RATE:.2f} s")


def noise(seconds):
    return rng.standard_normal(int(RATE * seconds))


def tone(freq, seconds, decay):
    t = t_of(seconds)
    return np.sin(2 * np.pi * freq * t) * np.exp(-t * decay)


def main():
    os.makedirs(OUT, exist_ok=True)

    # Sponge scrubbing: a wet, squishy brush noise (grains)
    for i in range(1, 4):
        d = 0.13 + 0.02 * i
        x = bandpass(noise(d), 500 + 150 * i, 2600)
        # (a little wobble: the sponge's squish)
        x *= 1 + 0.5 * np.sin(2 * np.pi * (18 + 4 * i) * t_of(d))
        write(f"scrub_{i}", x * envelope(len(x), 0.02, d * 0.6))

    # Spray: a hissing water stream (grains, overlapping a little)
    for i in range(1, 4):
        d = 0.22
        x = bandpass(noise(d), 1800, 7000) + 0.35 * bandpass(noise(d), 300, 900)
        write(f"spray_{i}", x * envelope(len(x), 0.03, 0.08), 0.55)
    # The water starting: a burst
    x = bandpass(noise(0.35), 600, 6000)
    write("splash", x * envelope(len(x), 0.005, 0.3, 3))

    # Towel rubbing: soft cloth (grains)
    for i in range(1, 4):
        d = 0.14
        x = bandpass(noise(d), 200 + 60 * i, 1400)
        write(f"towel_{i}", x * envelope(len(x), 0.03, 0.09), 0.6)

    # Foam bubbles popping
    for i in range(1, 4):
        d = 0.09
        t = t_of(d)
        f = (900 + 250 * i) * np.exp(-t * 18)
        x = np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.exp(-t * 55)
        x += 0.15 * highpass(noise(d), 3000) * np.exp(-t * 90)
        write(f"pop_{i}", x, 0.5)

    # A dish sliding in / out: a short whoosh
    d = 0.45
    t = t_of(d)
    x = noise(d)
    out = np.zeros_like(x)
    for k in range(0, len(x), 512):
        cut = 400 + 2600 * np.sin(np.pi * k / len(x))
        out[k:k + 512] = bandpass(x[k:k + 512], cut * 0.5, cut * 1.5)
    write("slide", out * envelope(len(out), 0.12, 0.25), 0.45)

    # Put away: a ceramic clink (inharmonic partials)
    d = 0.8
    x = sum(a * tone(f, d, dec) for f, a, dec in
            ((1850, 1.0, 9), (2930, 0.6, 12), (4410, 0.35, 16), (6120, 0.2, 22)))
    x += 0.2 * highpass(noise(d), 4000) * np.exp(-t_of(d) * 120)
    write("clink", x, 0.7)

    # A step done: a little two notes chime
    x = np.concatenate([tone(880, 0.12, 6), np.zeros(0)])
    x = np.concatenate([x, tone(1320, 0.45, 5)])
    write("done", x, 0.55)

    # The round over: a rising arpeggio, the last note held
    notes = [523.25, 659.25, 783.99, 1046.5]
    parts = [tone(f, 0.14, 4) + 0.3 * tone(f * 2, 0.14, 8) for f in notes[:-1]]
    parts.append(tone(notes[-1], 1.1, 2.2) + 0.3 * tone(notes[-1] * 2, 1.1, 4))
    write("finish", np.concatenate(parts), 0.7)

    # Role bar: a chibi picked up, dropped back, two swapping
    t = t_of(0.12)
    write("pick", np.sin(2 * np.pi * np.cumsum(500 + 900 * t / 0.12) / RATE) * envelope(len(t), 0.005, 0.08), 0.45)
    t = t_of(0.12)
    write("drop", np.sin(2 * np.pi * np.cumsum(900 - 500 * t / 0.12) / RATE) * envelope(len(t), 0.005, 0.08), 0.45)
    write("swap", np.concatenate([tone(660, 0.1, 10), tone(990, 0.3, 8)]), 0.5)


if __name__ == "__main__":
    main()
