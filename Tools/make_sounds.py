#!/usr/bin/env python3
"""Generates the two bundled alert sounds (Chime.wav, Bell.wav) into FloaTimer/Resources.
Synthesised here so the repo carries no third-party audio. Run: python3 Tools/make_sounds.py"""
import math, struct, wave, pathlib

RATE = 44100
OUT = pathlib.Path(__file__).resolve().parent.parent / "FloaTimer" / "Resources"

def tone(freqs, length, decay, start=0.0):
    """Sum of sine partials (freq, amplitude) with an exponential decay envelope."""
    n = int(length * RATE)
    return [(start + i / RATE,
             sum(a * math.sin(2 * math.pi * f * i / RATE) for f, a in freqs) * math.exp(-decay * i / RATE))
            for i in range(n)]

def render(name, notes, total):
    buf = [0.0] * int(total * RATE)
    for freqs, start, length, decay in notes:
        for t, v in tone(freqs, length, decay, start):
            idx = int(t * RATE)
            if idx < len(buf):
                buf[idx] += v
    peak = max(abs(v) for v in buf) or 1
    frames = b"".join(struct.pack("<h", int(v / peak * 0.8 * 32767)) for v in buf)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(frames)

# Chime: two rising soft notes (E6 → A6).
render("Chime", [([(1318.5, 1.0), (2637, 0.2)], 0.0, 0.9, 5.0),
                 ([(1760.0, 1.0), (3520, 0.2)], 0.18, 1.1, 4.0)], 1.3)
# Bell: inharmonic partials of a struck bell around A5.
render("Bell", [([(880, 1.0), (880 * 2.4, 0.5), (880 * 3.9, 0.25), (880 * 5.4, 0.12)], 0.0, 1.6, 2.5)], 1.6)
