#!/usr/bin/env python3
"""Generate undug brand derivatives, placeholder artwork, and original 30s clips.

All audio and artwork produced here is original placeholder material.
Nothing is sourced from Spotify, Apple Music, or any streaming catalog.
"""

from __future__ import annotations

import json
import math
import os
import struct
import sys
import subprocess
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
BRAND = ROOT / "Brand"
APP = ROOT / "undug"
ASSETS = APP / "Resources" / "Assets.xcassets"
ARTWORK = APP / "Resources" / "Artwork"
CLIPS = APP / "Resources" / "Clips"
CATALOG = APP / "Resources" / "catalog.json"

CHARCOAL = (0x17, 0x19, 0x17, 255)
IVORY = (0xF5, 0xF1, 0xE8, 255)
CHARTREUSE = (0xC8, 0xF0, 0x4A, 255)

ARTISTS = [
    {"id": "mira-vale", "name": "Mira Vale", "city": "Atlanta", "bio": "Late-night rap with close-mic verses and dusty drums.", "genres": ["rap"], "weeklyListeners": 4, "verified": True},
    {"id": "northline", "name": "Northline", "city": "Detroit", "bio": "Hard drums, clipped hooks, and city-night storytelling.", "genres": ["rap"], "weeklyListeners": 86, "verified": True},
    {"id": "kade-orin", "name": "Kade Orin", "city": "Houston", "bio": "Slow pocket rap with warm bass and spare arrangements.", "genres": ["rap"], "weeklyListeners": 41, "verified": True},
    {"id": "sable-circuit", "name": "Sable Circuit", "city": "London", "bio": "UK cadence over cracked snares and low synths.", "genres": ["rap", "alternative hip-hop"], "weeklyListeners": 22, "verified": True},
    {"id": "lumen-grey", "name": "Lumen Grey", "city": "Toronto", "bio": "Soft R&B with stacked harmonies and night-drive keys.", "genres": ["R&B"], "weeklyListeners": 63, "verified": True},
    {"id": "ada-sol", "name": "Ada Sol", "city": "Los Angeles", "bio": "Bright R&B choruses over loose, live-feeling drums.", "genres": ["R&B"], "weeklyListeners": 118, "verified": True},
    {"id": "velvet-pier", "name": "Velvet Pier", "city": "Chicago", "bio": "Velvet leads, muted guitar, and patient grooves.", "genres": ["R&B"], "weeklyListeners": 9, "verified": True},
    {"id": "nia-rowe", "name": "Nia Rowe", "city": "Philadelphia", "bio": "Quiet-storm writing with a dry, close vocal.", "genres": ["R&B"], "weeklyListeners": 3, "verified": True},
    {"id": "paper-lantern", "name": "Paper Lantern", "city": "Brooklyn", "bio": "Alternative hip-hop with tape hiss and off-grid drums.", "genres": ["alternative hip-hop"], "weeklyListeners": 27, "verified": True},
    {"id": "soft-static", "name": "Soft Static", "city": "Montreal", "bio": "Hazy loops, spoken hooks, and room-tone percussion.", "genres": ["alternative hip-hop"], "weeklyListeners": 14, "verified": True},
    {"id": "elm-radio", "name": "Elm Radio", "city": "Manchester", "bio": "Melodic rap with radio-static textures and wide pads.", "genres": ["alternative hip-hop", "R&B"], "weeklyListeners": 51, "verified": True},
    {"id": "rio-paloma", "name": "Rio Paloma", "city": "Oakland", "bio": "Jazz-leaning alternative hip-hop with brushed drums.", "genres": ["alternative hip-hop"], "weeklyListeners": 2, "verified": True},
    {"id": "night-orchard", "name": "Night Orchard", "city": "Berlin", "bio": "Nocturnal electronic music with long filter sweeps.", "genres": ["EDM"], "weeklyListeners": 74, "verified": True},
    {"id": "halo-drift", "name": "Halo Drift", "city": "Melbourne", "bio": "Vocal house sketches with airy toplines.", "genres": ["EDM", "R&B"], "weeklyListeners": 33, "verified": True},
    {"id": "bass-meridian", "name": "Bass Meridian", "city": "Miami", "bio": "Bass-heavy club tracks with clipped percussion.", "genres": ["EDM"], "weeklyListeners": 95, "verified": True},
    {"id": "vela-room", "name": "Vela Room", "city": "Amsterdam", "bio": "Small-room electronic music, still finding a first crowd.", "genres": ["EDM"], "weeklyListeners": 1, "verified": True},
    {"id": "marrow-tide", "name": "Marrow & Tide", "city": "New Orleans", "bio": "Rap verses over R&B chords and humid drums.", "genres": ["rap", "R&B"], "weeklyListeners": 18, "verified": True},
    {"id": "glass-frequency", "name": "Glass Frequency", "city": "Seattle", "bio": "Alternative hip-hop that slips into club tempos.", "genres": ["alternative hip-hop", "EDM"], "weeklyListeners": 11, "verified": True},
    {"id": "copper-hour", "name": "Copper Hour", "city": "Vancouver", "bio": "R&B writing with alternative hip-hop drums.", "genres": ["R&B", "alternative hip-hop"], "weeklyListeners": 7, "verified": True},
    {"id": "june-harbor", "name": "June Harbor", "city": "Lisbon", "bio": "Melodic rap with a warm hook and open space.", "genres": ["rap", "alternative hip-hop"], "weeklyListeners": 6, "verified": True},
    {"id": "red-ledger", "name": "Red Ledger", "city": "Birmingham", "bio": "Direct rap with dry drums and short, memorable lines.", "genres": ["rap"], "weeklyListeners": 38, "verified": True},
    {"id": "opal-circuit", "name": "Opal Circuit", "city": "Glasgow", "bio": "Electronic sketches built from pulse, noise, and a thin vocal.", "genres": ["EDM"], "weeklyListeners": 5, "verified": True},
    {"id": "silver-interval", "name": "Silver Interval", "city": "Atlanta", "bio": "R&B demos with close harmony and unhurried bass.", "genres": ["R&B"], "weeklyListeners": 12, "verified": True},
    {"id": "low-atlas", "name": "Low Atlas", "city": "Leeds", "bio": "Alternative hip-hop with heavy low end and sparse rhymes.", "genres": ["alternative hip-hop", "rap"], "weeklyListeners": 8, "verified": True},
]

TRACKS = [
    ("mira-vale", "Porch Light Cipher", "rap", None, ["melodic"], False, True, None, None),
    ("mira-vale", "Second Floor Static", "rap", "alternative hip-hop", ["atmospheric"], False, False, None, "https://example.com/undug/mira-vale/second-floor-static"),
    ("northline", "Night Bus", "rap", None, ["bass-heavy"], False, False, None, "https://example.com/undug/northline/night-bus"),
    ("northline", "Cold Open", "rap", None, ["melodic"], True, False, None, "https://example.com/undug/northline/cold-open"),
    ("kade-orin", "Slow Pocket", "rap", "R&B", ["melodic"], False, False, None, "https://example.com/undug/kade-orin/slow-pocket"),
    ("kade-orin", "Unlisted Demo", "rap", None, ["atmospheric"], False, True, "2027-02-14", None),
    ("sable-circuit", "Westway", "rap", "alternative hip-hop", ["atmospheric"], False, False, None, "https://example.com/undug/sable-circuit/westway"),
    ("sable-circuit", "Low Ceiling", "rap", None, ["bass-heavy"], True, False, None, None),
    ("lumen-grey", "After Hours Key", "R&B", None, ["melodic", "atmospheric"], False, False, None, "https://example.com/undug/lumen-grey/after-hours-key"),
    ("lumen-grey", "Hold the Note", "R&B", None, ["melodic"], False, True, "2027-01-20", None),
    ("ada-sol", "Open Window", "R&B", None, ["melodic"], False, False, None, "https://example.com/undug/ada-sol/open-window"),
    ("ada-sol", "Bright Room", "R&B", "EDM", ["melodic"], False, False, None, "https://example.com/undug/ada-sol/bright-room"),
    ("velvet-pier", "Muted Gold", "R&B", None, ["atmospheric"], False, False, None, None),
    ("velvet-pier", "Pier Light", "R&B", None, ["melodic"], False, True, None, None),
    ("nia-rowe", "Quiet Floor", "R&B", None, ["atmospheric"], False, False, None, None),
    ("nia-rowe", "First Take", "R&B", None, ["melodic"], False, True, "2027-03-01", None),
    ("paper-lantern", "Tape Hiss", "alternative hip-hop", None, ["atmospheric"], False, False, None, "https://example.com/undug/paper-lantern/tape-hiss"),
    ("paper-lantern", "Off Grid", "alternative hip-hop", "rap", ["bass-heavy"], False, False, None, None),
    ("soft-static", "Room Tone", "alternative hip-hop", None, ["atmospheric"], False, False, None, None),
    ("soft-static", "Spoken Loop", "alternative hip-hop", None, ["melodic"], False, True, None, None),
    ("elm-radio", "Wide Pad", "alternative hip-hop", "R&B", ["melodic", "atmospheric"], False, False, None, "https://example.com/undug/elm-radio/wide-pad"),
    ("elm-radio", "Signal Fade", "alternative hip-hop", None, ["atmospheric"], False, False, None, None),
    ("rio-paloma", "Brushed Snare", "alternative hip-hop", None, ["atmospheric"], False, False, None, None),
    ("rio-paloma", "Unheard Reel", "alternative hip-hop", None, ["melodic"], False, True, None, None),
    ("night-orchard", "Filter Sweep", "EDM", None, ["atmospheric"], False, False, None, "https://example.com/undug/night-orchard/filter-sweep"),
    ("night-orchard", "Afterclub", "EDM", None, ["bass-heavy"], False, False, None, None),
    ("halo-drift", "Air Topline", "EDM", "R&B", ["melodic"], False, False, None, "https://example.com/undug/halo-drift/air-topline"),
    ("halo-drift", "House Sketch", "EDM", None, ["melodic"], False, True, "2027-02-02", None),
    ("bass-meridian", "Clipped Kick", "EDM", None, ["bass-heavy"], False, False, None, "https://example.com/undug/bass-meridian/clipped-kick"),
    ("bass-meridian", "Floor Two", "EDM", None, ["bass-heavy"], True, False, None, None),
    ("vela-room", "Small Room", "EDM", None, ["atmospheric"], False, False, None, None),
    ("vela-room", "First Crowd", "EDM", None, ["melodic"], False, True, None, None),
    ("marrow-tide", "Humid Drums", "rap", "R&B", ["melodic"], False, False, None, "https://example.com/undug/marrow-tide/humid-drums"),
    ("marrow-tide", "Tide Verse", "rap", "R&B", ["atmospheric"], False, True, None, None),
    ("glass-frequency", "Club Slip", "alternative hip-hop", "EDM", ["bass-heavy"], False, False, None, None),
    ("glass-frequency", "Thin Vocal", "alternative hip-hop", "EDM", ["atmospheric"], False, False, None, "https://example.com/undug/glass-frequency/thin-vocal"),
    ("copper-hour", "Unhurried", "R&B", "alternative hip-hop", ["melodic"], False, False, None, None),
    ("copper-hour", "Copper Demo", "R&B", None, ["atmospheric"], False, True, "2027-04-11", None),
    ("june-harbor", "Open Space", "rap", "alternative hip-hop", ["melodic"], False, False, None, "https://example.com/undug/june-harbor/open-space"),
    ("june-harbor", "Warm Hook", "rap", None, ["melodic"], False, False, None, None),
    ("red-ledger", "Short Line", "rap", None, ["bass-heavy"], False, False, None, "https://example.com/undug/red-ledger/short-line"),
    ("red-ledger", "Dry Drum", "rap", None, ["atmospheric"], True, False, None, None),
    ("opal-circuit", "Pulse Noise", "EDM", None, ["atmospheric"], False, False, None, None),
    ("opal-circuit", "Thin Signal", "EDM", "alternative hip-hop", ["atmospheric"], False, True, None, None),
    ("silver-interval", "Close Harmony", "R&B", None, ["melodic"], False, False, None, "https://example.com/undug/silver-interval/close-harmony"),
    ("silver-interval", "Unreleased Interval", "R&B", None, ["melodic"], False, True, None, None),
    ("low-atlas", "Heavy Low", "alternative hip-hop", "rap", ["bass-heavy"], False, False, None, None),
    ("low-atlas", "Sparse Rhyme", "alternative hip-hop", None, ["atmospheric"], False, False, None, None),
]


def slug(text: str) -> str:
    return (
        text.lower()
        .replace("&", "and")
        .replace("'", "")
        .replace(" ", "-")
    )


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    candidates = [
        "/System/Library/Fonts/Supplemental/Futura.ttc",
        "/System/Library/Fonts/Supplemental/GillSans.ttc",
        "/System/Library/Fonts/Supplemental/Georgia.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size=size, index=1 if bold and path.endswith(".ttc") else 0)
            except OSError:
                continue
    return ImageFont.load_default()


def chroma_to_alpha(src: Image.Image, key: tuple[int, int, int], tolerance: int = 28) -> Image.Image:
    arr = np.array(src.convert("RGBA"))
    rgb = arr[:, :, :3].astype(np.int16)
    key_arr = np.array(key, dtype=np.int16)
    mask = np.all(np.abs(rgb - key_arr) <= tolerance, axis=2)
    arr[:, :, 3] = np.where(mask, 0, arr[:, :, 3])
    return Image.fromarray(arr)


def recolor_ink(img: Image.Image, ink: tuple[int, int, int]) -> Image.Image:
    arr = np.array(img.convert("RGBA"))
    r, g, b, a = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2], arr[:, :, 3]
    chartreuse = (g > 180) & (r > 140) & (b < 140) & (a > 0)
    dark = ((r.astype(np.int16) + g.astype(np.int16) + b.astype(np.int16)) / 3 < 80) & (a > 0) & ~chartreuse
    arr[:, :, 0] = np.where(dark, ink[0], r)
    arr[:, :, 1] = np.where(dark, ink[1], g)
    arr[:, :, 2] = np.where(dark, ink[2], b)
    return Image.fromarray(arr)


def process_brand() -> None:
    icon = Image.open(BRAND / "AppIcon.png").convert("RGB")
    icon_1024 = icon.resize((1024, 1024), Image.Resampling.LANCZOS)
    icon_path = ASSETS / "AppIcon.appiconset" / "AppIcon.png"
    icon_1024.save(icon_path, "PNG")

    wordmark = Image.open(BRAND / "Wordmark.png")
    transparent = chroma_to_alpha(wordmark, (0xF5, 0xF1, 0xE8), tolerance=22)
    # Trim empty margins.
    bbox = transparent.getbbox()
    if bbox:
        transparent = transparent.crop(bbox)
    transparent.save(ASSETS / "Wordmark.imageset" / "Wordmark.png", "PNG")

    light = recolor_ink(transparent, (0xF5, 0xF1, 0xE8))
    light.save(ASSETS / "WordmarkLight.imageset" / "WordmarkLight.png", "PNG")


def sleeve_palette(index: int) -> list[tuple[int, int, int]]:
    palettes = [
        [(18, 28, 32), (28, 92, 98), (214, 112, 62), (236, 196, 142)],
        [(28, 22, 18), (168, 72, 42), (232, 164, 78), (92, 48, 36)],
        [(16, 24, 28), (46, 122, 118), (232, 214, 176), (18, 64, 72)],
        [(26, 18, 28), (168, 64, 112), (72, 168, 164), (232, 196, 168)],
        [(22, 26, 18), (86, 112, 48), (214, 168, 72), (48, 64, 36)],
        [(16, 20, 34), (64, 92, 168), (214, 122, 86), (186, 206, 232)],
        [(30, 20, 18), (196, 78, 52), (232, 186, 96), (72, 36, 32)],
        [(18, 28, 24), (52, 128, 96), (214, 196, 120), (28, 72, 64)],
        [(24, 20, 16), (48, 86, 92), (208, 96, 58), (232, 214, 186)],
        [(20, 18, 28), (92, 64, 148), (214, 148, 86), (48, 36, 72)],
        [(18, 26, 22), (196, 92, 64), (64, 132, 112), (232, 208, 164)],
        [(22, 24, 18), (168, 148, 64), (72, 96, 64), (228, 216, 176)],
    ]
    return palettes[index % len(palettes)]


def _ribbon(draw: ImageDraw.ImageDraw, size: int, rng: np.random.Generator, color: tuple[int, int, int], width: float, phase: float) -> None:
    points_top = []
    points_bot = []
    amp = float(rng.uniform(0.08, 0.18))
    freq = float(rng.uniform(1.1, 2.4))
    tilt = float(rng.uniform(-0.35, 0.35))
    y0 = float(rng.uniform(0.18, 0.82))
    for step in range(28):
        t = step / 27
        x = t * size
        y = (y0 + tilt * (t - 0.5) + amp * math.sin((t * freq + phase) * math.pi * 2)) * size
        points_top.append((x, y - width * size))
        points_bot.append((x, y + width * size))
    draw.polygon(points_top + points_bot[::-1], fill=color)


def draw_artwork(artist: dict, index: int, path: Path) -> None:
    """Abstract sleeve art. Text and the vinyl are drawn by the app, not baked in."""
    size = 1200
    rng = np.random.default_rng(index * 97 + 11)
    colors = sleeve_palette(index)
    bg, deep, accent, light = colors
    yy, xx = np.mgrid[0:size, 0:size]
    nx = xx / size
    ny = yy / size
    field = np.zeros((size, size, 3), dtype=np.float32)
    field[:] = np.array(bg, dtype=np.float32)
    wash = np.clip(0.35 + 0.65 * (0.55 * nx + 0.45 * (1 - ny)), 0, 1)
    field = field * (1 - 0.55 * wash[..., None]) + np.array(deep, dtype=np.float32) * (0.55 * wash[..., None])
    img = Image.fromarray(np.clip(field, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(img, "RGBA")

    mode = index % 4
    if artist.get("id") == "copper-hour":
        mode = 0
        bg, deep, accent, light = (16, 28, 32), (22, 78, 84), (206, 104, 52), (232, 176, 112)
        field[:] = np.array(bg, dtype=np.float32)
        wash = np.clip(0.25 + 0.75 * nx, 0, 1)
        field = field * (1 - 0.7 * wash[..., None]) + np.array(accent, dtype=np.float32) * (0.55 * wash[..., None])
        img = Image.fromarray(np.clip(field, 0, 255).astype(np.uint8), mode="RGB")
        draw = ImageDraw.Draw(img, "RGBA")
    if mode == 0:
        _ribbon(draw, size, rng, accent + (235,), 0.16, 0.1 * index)
        _ribbon(draw, size, rng, light + (210,), 0.07, 0.4 + 0.07 * index)
        _ribbon(draw, size, rng, deep + (180,), 0.11, 0.8)
    elif mode == 1:
        for i in range(4):
            cx = float(rng.uniform(0.15, 0.85)) * size
            cy = float(rng.uniform(0.12, 0.88)) * size
            rx = float(rng.uniform(0.22, 0.48)) * size
            ry = float(rng.uniform(0.18, 0.42)) * size
            color = (accent if i % 2 == 0 else light) + (220,)
            draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=color)
        _ribbon(draw, size, rng, deep + (200,), 0.08, 0.25 * index)
    elif mode == 2:
        _ribbon(draw, size, rng, accent + (230,), 0.13, 0.2 * index)
        _ribbon(draw, size, rng, light + (200,), 0.06, 0.55 + 0.1 * index)
        _ribbon(draw, size, rng, deep + (190,), 0.1, 0.9)
        cx = float(rng.uniform(0.55, 0.82)) * size
        cy = float(rng.uniform(0.18, 0.42)) * size
        r = float(rng.uniform(0.1, 0.18)) * size
        draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=light + (210,))
    else:
        _ribbon(draw, size, rng, accent + (230,), 0.2, 0.15 * index)
        for i in range(3):
            cx = float(rng.uniform(0.2, 0.8)) * size
            cy = float(rng.uniform(0.2, 0.8)) * size
            r = float(rng.uniform(0.08, 0.18)) * size
            draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=light + (230,), width=int(0.018 * size))
        _ribbon(draw, size, rng, light + (190,), 0.05, 0.55)

    img = img.filter(ImageFilter.GaussianBlur(radius=1.1))
    arr = np.asarray(img).astype(np.float32)
    vignette = np.clip(1.12 - 0.7 * ((nx - 0.5) ** 2 + (ny - 0.46) ** 2) * 1.8, 0.62, 1.0)
    arr *= vignette[..., None]
    grain = rng.normal(0, 4.0, arr.shape)
    arr = np.clip(arr + grain, 0, 255).astype(np.uint8)
    Image.fromarray(arr, mode="RGB").save(path, "JPEG", quality=90, optimize=True, progressive=True)


def midi(n: float) -> float:
    return 440.0 * (2.0 ** ((n - 69.0) / 12.0))


def env(t: float, attack: float, release: float, duration: float) -> float:
    if t < 0 or t > duration:
        return 0.0
    if t < attack:
        return t / max(attack, 1e-6)
    if t > duration - release:
        return max(0.0, (duration - t) / max(release, 1e-6))
    return 1.0


def synth_clip(path: Path, seed: int, genre: str) -> None:
    sr = 22050
    duration = 30.0
    n = int(sr * duration)
    t = np.arange(n, dtype=np.float64) / sr
    rng = np.random.default_rng(seed)

    if genre == "EDM":
        bpm = 118 + (seed % 8)
        root = 45 + (seed % 5)
    elif genre == "R&B":
        bpm = 78 + (seed % 10)
        root = 48 + (seed % 4)
    elif genre == "alternative hip-hop":
        bpm = 84 + (seed % 12)
        root = 43 + (seed % 6)
    else:
        bpm = 86 + (seed % 10)
        root = 41 + (seed % 5)

    beat = 60.0 / bpm
    scale = np.array([0, 2, 4, 7, 9, 11] if genre == "R&B" else [0, 3, 5, 7, 10])
    chord = np.array([0, 7, 12] if genre == "EDM" else [0, 3, 7])

    step = t / beat
    beat_index = np.floor(step).astype(int)
    beat_pos = step - beat_index
    bar_pos = (step / 4.0) - np.floor(step / 4.0)
    kick_t = beat_pos * beat

    kick_gate = np.ones(n) if genre == "EDM" else ((beat_index % 2) == 0).astype(np.float64)
    kick = np.sin(2 * np.pi * (90 - 50 * np.minimum(kick_t * 8, 1)) * kick_t) * np.exp(-kick_t * 14) * kick_gate

    snare_gate = ((beat_index % 4) == 1) | ((beat_index % 4) == 3)
    snare = (rng.random(n) * 2 - 1) * np.exp(-kick_t * 18) * 0.35 * snare_gate

    hat_t = ((step * 2) - np.floor(step * 2)) * (beat / 2)
    hat = (rng.random(n) * 2 - 1) * np.exp(-hat_t * 40) * (0.12 if genre == "EDM" else 0.08)

    chord_index = (np.floor(step / 2).astype(int) % len(chord))
    bass_note = root + chord[chord_index] - 12
    bass = np.sin(2 * np.pi * 440.0 * (2.0 ** ((bass_note - 69.0) / 12.0)) * t) * 0.22
    bass *= 0.7 + 0.3 * np.sin(2 * np.pi * t / (beat * 4))

    stab_env = np.exp(-bar_pos * beat * 4 * (2.2 if genre == "R&B" else 3.4))
    stab = np.zeros(n)
    for interval in chord:
        stab += np.sin(2 * np.pi * midi(root + 12 + int(interval)) * t)
    stab *= 0.07 * stab_env

    degree = scale[beat_index % len(scale)]
    mel_note = root + 24 + degree + (seed % 3)
    melody = np.sin(2 * np.pi * 440.0 * (2.0 ** ((mel_note - 69.0) / 12.0)) * t) * 0.09
    phrase = np.mod(t, beat * 2)
    melody *= np.clip(np.minimum(phrase / 0.02, (beat * 1.6 - phrase) / 0.2), 0, 1)

    fade = np.ones(n)
    fade = np.where(t < 0.4, t / 0.4, fade)
    fade = np.where(t > duration - 0.8, np.maximum(0.0, (duration - t) / 0.8), fade)

    samples = (kick * 0.7 + snare + hat + bass + stab + melody) * fade * 0.55
    peak = max(0.001, float(np.max(np.abs(samples))))
    pcm = np.clip(samples * (0.89 / peak), -1, 1)
    pcm_i16 = (pcm * 32767).astype(np.int16)

    wav_path = path.with_suffix(".wav")
    with wave.open(str(wav_path), "w") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(sr)
        wav.writeframes(pcm_i16.tobytes())

    subprocess.run(
        [
            "ffmpeg", "-y", "-i", str(wav_path),
            "-c:a", "aac", "-b:a", "80k", "-ar", "44100",
            str(path),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    wav_path.unlink()


def write_catalog() -> None:
    artists = []
    for artist in ARTISTS:
        artists.append(
            {
                **artist,
                "artwork": "" if artist["id"] in {"nia-rowe", "rio-paloma", "vela-room", "opal-circuit"} else f"{artist['id']}-profile.jpg",
            }
        )

    tracks = []
    for index, row in enumerate(TRACKS):
        artist_id, title, primary, secondary, descriptors, explicit, unreleased, planned, link = row
        track_id = f"{artist_id}-{slug(title)}"
        tracks.append(
            {
                "id": track_id,
                "artistId": artist_id,
                "title": title,
                "primaryGenre": primary,
                "secondaryGenre": secondary,
                "descriptors": descriptors,
                "explicit": explicit,
                "unreleased": unreleased,
                "plannedReleaseDate": planned,
                "releaseURL": link,
                "clip": f"{track_id}.m4a",
                "durationSeconds": 30,
                "status": "approved",
                "territories": ["US", "CA", "GB", "AU"],
                "excerptStartSeconds": round((index % 7) * 1.2, 1),
            }
        )
        covers = {
            "mira-vale-second-floor-static": "mira-vale-second-floor-static-cover.jpg",
            "lumen-grey-after-hours-key": "lumen-grey-after-hours-key-cover.jpg",
            "northline-night-bus": "northline-night-bus-cover.jpg",
            "ada-sol-open-window": "ada-sol-open-window-cover.jpg",
            "paper-lantern-tape-hiss": "paper-lantern-tape-hiss-cover.jpg",
            "copper-hour-unhurried": "copper-hour-unhurried-cover.jpg",
        }
        if track_id in covers:
            tracks[-1]["coverArt"] = covers[track_id]

    CATALOG.write_text(json.dumps({"artists": artists, "tracks": tracks}, indent=2) + "\n")


def main() -> None:
    artwork_only = "--artwork-only" in sys.argv
    ARTWORK.mkdir(parents=True, exist_ok=True)
    CLIPS.mkdir(parents=True, exist_ok=True)
    if not artwork_only:
        process_brand()
        write_catalog()

    for index, artist in enumerate(ARTISTS):
        draw_artwork(artist, index, ARTWORK / f"{artist['id']}.jpg")

    if artwork_only:
        print("artwork done")
        return

    catalog = json.loads(CATALOG.read_text())
    for index, track in enumerate(catalog["tracks"]):
        synth_clip(CLIPS / track["clip"], seed=index + 3, genre=track["primaryGenre"])
        print(f"clip {index + 1}/{len(catalog['tracks'])}: {track['clip']}")

    print("done")


if __name__ == "__main__":
    main()
