#!/usr/bin/env python3
"""Generates res://assets/textures/sky/nebula_panorama.png (equirectangular,
seamless, sphere-sampled 3D noise -> no seam / no pole pinching).
Owner: Lead Architect.  Usage: python3 tools/sky/gen_nebula_panorama.py [out.png] [width]
"""
import sys
import numpy as np
from PIL import Image

OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/textures/sky/nebula_panorama.png"
W = int(sys.argv[2]) if len(sys.argv) > 2 else 2048
H = W // 2
rng = np.random.default_rng(2011)


def hash3(ix, iy, iz, seed):
    h = (ix.astype(np.int64) * 73856093) ^ (iy.astype(np.int64) * 19349663) ^ (iz.astype(np.int64) * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    h = h ^ (h >> 16)
    return (h & 0xFFFFFF).astype(np.float32) / float(0xFFFFFF)


def value_noise(p, seed):
    pf = np.floor(p)
    f = p - pf
    i = pf.astype(np.int64)
    u = f * f * (3.0 - 2.0 * f)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (u[..., 0] if dx else 1 - u[..., 0]) * (u[..., 1] if dy else 1 - u[..., 1]) * (u[..., 2] if dz else 1 - u[..., 2])
                out = out + w * hash3(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz, seed)
    return out


def fbm(p, octaves, seed, lac=2.03, gain=0.5):
    amp, tot, norm = 1.0, 0.0, 0.0
    for o in range(octaves):
        tot = tot + amp * value_noise(p, seed + o * 101)
        norm += amp
        amp *= gain
        p = p * lac + 3.7
    return tot / norm


u = (np.arange(W) + 0.5) / W
v = (np.arange(H) + 0.5) / H
uu, vv = np.meshgrid(u, v)
lon = uu * 2 * np.pi - np.pi
lat = np.pi / 2 - vv * np.pi
d = np.stack([np.cos(lat) * np.sin(lon), np.sin(lat), np.cos(lat) * np.cos(lon)], -1).astype(np.float32)

# --- Milky way band ---
n = np.array([0.25, 0.92, 0.30], np.float32); n /= np.linalg.norm(n)
t = d @ n
core_dir = np.array([0.85, -0.2, -0.48], np.float32); core_dir /= np.linalg.norm(core_dir)
core = np.exp(-(np.arccos(np.clip(d @ core_dir, -1, 1)) ** 2) / 0.35)
warp = fbm(d * 2.2, 4, 7) - 0.5
tw = t + warp * 0.12
width = 0.075 + 0.11 * core + 0.04 * fbm(d * 1.3 + 9.0, 3, 5)
band = np.exp(-(tw / width) ** 2)
clumps = np.clip(fbm(d * 3.1 + 2.0, 5, 13) * 1.6 - 0.35, 0, 1.6)
ridge = 1.0 - np.abs(fbm(d * 7.0 + 1.0, 6, 17) * 2.0 - 1.0)
detail = 0.35 * clumps + 0.65 * ridge ** 2.2
dust = np.clip((fbm(d * 10.0 + 5.0, 6, 23) - 0.42) * 2.8, 0, 1)
rift = np.exp(-((tw - 0.012) / (0.028 + 0.03 * core)) ** 2) * np.clip(fbm(d * 5.0 + 8.0, 5, 29) * 1.8 - 0.2, 0, 1)
mw = band * detail * (1.0 - 0.8 * dust * band) * (1.0 - 0.85 * rift) * (0.35 + 1.6 * core)
mw_col = np.stack([1.0 + 0.0 * t, 0.90 + 0.0 * t, 0.80 + 0.15 * (1 - core)], -1)
mw_col = mw_col * (1 - 0.45 * core[..., None]) + np.array([1.0, 0.70, 0.42]) * 0.45 * core[..., None]

# --- Coloured nebulae ---
neb = np.zeros_like(d)
for seed, col, scale, thr, amp in [
    (31, (0.55, 0.18, 0.85), 1.6, 0.58, 0.9),
    (47, (0.10, 0.55, 0.70), 1.9, 0.60, 0.8),
    (59, (0.85, 0.20, 0.30), 2.3, 0.63, 0.7),
]:
    m = fbm(d * scale + seed, 5, seed)
    m = np.clip((m - thr) / (1 - thr), 0, 1) ** 1.6
    m *= 0.55 + 0.9 * fbm(d * scale * 4.0 + seed, 5, seed + 3)
    neb += m[..., None] * np.array(col, np.float32) * amp

# --- faint unresolved star haze inside the band ---
haze = (rng.random((H, W)) > 0.9965).astype(np.float32) * rng.random((H, W)) * band * 0.6

lin = mw[..., None] * mw_col * 0.11 + neb * 0.045 + haze[..., None] * 0.25
lin = np.clip(lin, 0, 1)
srgb = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.power(lin, 1 / 2.4) - 0.055)
img = (np.clip(srgb, 0, 1) * 255 + rng.random(srgb.shape) * 0.9).astype(np.uint8)
Image.fromarray(img, "RGB").save(OUT, optimize=True)
print("wrote", OUT, img.shape, "mean", img.mean())
