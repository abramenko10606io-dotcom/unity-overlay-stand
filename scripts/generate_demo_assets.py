#!/usr/bin/env python3
"""Synthesizes the built-in demo tracks and launcher icons (no third-party audio).

pip install numpy lameenc pillow
"""
from pathlib import Path

import lameenc
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent / "app"
SR = 44100

# file, bpm, root (MIDI), chord degrees, drum style, lead brightness
TRACKS = [
    ("neon_tide", 100, 57, [0, 5, 3, 4], "four", 0.5),
    ("glass_rain", 84, 62, [0, 3, 5, 4], "soft", 0.3),
    ("aurora_drive", 118, 52, [0, 5, 2, 6], "four", 0.8),
    ("paper_planes", 92, 60, [0, 4, 5, 3], "soft", 0.4),
    ("violet_hour", 76, 55, [0, 2, 3, 4], "none", 0.2),
    ("copper_sky", 108, 59, [0, 6, 5, 6], "break", 0.6),
    ("night_ferry", 96, 50, [0, 3, 0, 4], "break", 0.5),
    ("first_light", 124, 64, [0, 4, 1, 5], "four", 0.7),
]
MINOR = [0, 2, 3, 5, 7, 8, 10]
rng = np.random.default_rng(7)


def note(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def tone(freq, seconds, attack, release, harmonics):
    t = np.arange(int(seconds * SR)) / SR
    wave = sum(a * np.sin(2 * np.pi * freq * k * t) for k, a in harmonics)
    env = np.minimum(1, t / attack) * np.clip((seconds - t) / release, 0, 1)
    return wave * env


def add(buf, start, sound, gain):
    a = int(start * SR)
    b = min(len(buf), a + len(sound))
    if b > a:
        buf[a:b] += sound[: b - a] * gain


def kick():
    t = np.arange(int(0.25 * SR)) / SR
    return np.sin(2 * np.pi * (48 * t + 30 * (1 - np.exp(-t * 30)) / 30 * 3)) * np.exp(-t * 14)


def noise(seconds, decay):
    t = np.arange(int(seconds * SR)) / SR
    white = rng.standard_normal(len(t))
    return np.diff(white, prepend=0) * np.exp(-t * decay)


def scale_note(root, degree):
    octave, step = divmod(degree, 7)
    return root + 12 * octave + MINOR[step]


def render(bpm, root, degrees, drums, bright, seconds=42.0):
    buf = np.zeros(int(seconds * SR))
    beat = 60 / bpm
    bar = beat * 4
    pattern = rng.permutation([0, 2, 4, 7, 4, 2, 6, 4])
    for i in range(int(seconds / bar) + 1):
        start = i * bar
        degree = degrees[i % len(degrees)]
        chord = [scale_note(root, degree + k) for k in (0, 2, 4)]
        for n in chord:  # pad
            add(buf, start, tone(note(n), bar, 0.4, 0.5, [(1, 1), (2, 0.25), (1.004, 0.6)]), 0.07)
        for b in range(4):  # bass
            add(buf, start + b * beat, tone(note(chord[0] - 24), beat * 0.9, 0.01, 0.15,
                                            [(1, 1), (2, 0.3)]), 0.17)
        if i >= 2:  # arpeggio
            for s in range(8):
                n = scale_note(root, degree + int(pattern[(s + i) % 8])) + 12
                pluck = tone(note(n), beat * 0.8, 0.005, beat * 0.6,
                             [(1, 1), (2, bright * 0.5), (3, bright * 0.25)])
                add(buf, start + s * beat / 2, pluck, 0.09)
                add(buf, start + s * beat / 2 + beat * 0.75, pluck, 0.03)  # echo
        if drums != "none" and i >= 4:
            for b in range(4):
                if drums == "four" or (drums == "soft" and b in (0, 2)) or (drums == "break" and b == 0):
                    add(buf, start + b * beat, kick(), 0.42 if drums != "soft" else 0.28)
                if drums == "break" and b == 2:
                    add(buf, start + b * beat - beat / 2, kick(), 0.3)
                if b in (1, 3):
                    add(buf, start + b * beat, noise(0.18, 25), 0.06)
                add(buf, start + b * beat + beat / 2, noise(0.06, 70), 0.035)
    fade = int(2.5 * SR)
    buf[:fade] *= np.linspace(0, 1, fade)
    buf[-fade:] *= np.linspace(1, 0, fade)
    buf = np.tanh(buf * 1.4)
    return (buf / np.max(np.abs(buf)) * 0.85 * 32767).astype(np.int16)


def encode(pcm, path):
    enc = lameenc.Encoder()
    enc.set_bit_rate(96)
    enc.set_in_sample_rate(SR)
    enc.set_channels(1)
    enc.set_quality(2)
    path.write_bytes(enc.encode(pcm.tobytes()) + enc.flush())


def icon(size=1024, background=True):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    if background:
        yy, xx = np.mgrid[0:size, 0:size] / size
        base = np.array([14, 12, 28]) + np.zeros((size, size, 3))
        for (cx, cy, color) in [(0.15, 0.1, (124, 92, 255)), (0.95, 0.35, (0, 196, 210)), (0.4, 1.05, (255, 70, 150))]:
            w = np.clip(1 - np.hypot(xx - cx, yy - cy) / 0.85, 0, 1)[..., None] ** 1.6
            base = base * (1 - w) + np.array(color) * w
        img = Image.fromarray(base.astype(np.uint8)).convert("RGBA")
    glass = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(glass)
    c, r = size / 2, size * 0.27
    d.ellipse([c - r, c - r, c + r, c + r], fill=(255, 255, 255, 58), outline=(255, 255, 255, 190), width=size // 80)
    # equalizer bars form the mark
    for i, h in enumerate([0.12, 0.24, 0.34, 0.2, 0.1]):
        x = c + (i - 2) * size * 0.072
        d.rounded_rectangle([x - size * 0.022, c - size * h / 2, x + size * 0.022, c + size * h / 2],
                            radius=size * 0.022, fill=(255, 255, 255, 250))
    shadow = glass.filter(ImageFilter.GaussianBlur(size // 60))
    img.alpha_composite(shadow)
    img.alpha_composite(glass)
    return img


def main():
    demo = ROOT / "assets" / "demo"
    demo.mkdir(parents=True, exist_ok=True)
    for name, bpm, root, degrees, drums, bright in TRACKS:
        pcm = render(bpm, root, degrees, drums, bright)
        encode(pcm, demo / f"{name}.mp3")
        print(name, len(pcm) / SR)
    res = ROOT / "android" / "app" / "src" / "main" / "res"
    full, fg = icon(), icon(background=False)
    back = icon()
    for density, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        out = res / f"mipmap-{density}"
        out.mkdir(parents=True, exist_ok=True)
        rounded = full.copy()
        mask = Image.new("L", full.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, *full.size], radius=full.size[0] // 4, fill=255)
        rounded.putalpha(mask)
        rounded.resize((px, px), Image.LANCZOS).save(out / "ic_launcher.png")
        fg.resize((px * 9 // 4, px * 9 // 4), Image.LANCZOS).save(out / "ic_foreground.png")
        back.resize((px * 9 // 4, px * 9 // 4), Image.LANCZOS).save(out / "ic_background.png")


if __name__ == "__main__":
    main()
