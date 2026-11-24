"""Draws Capitalism/Modern/arrow.tga: the navigation arrow (white, pointing up; the game tints it by how far off course you are).
A folded arrowhead with rounded corners and a dark outline; the left half is a little darker so it reads as a solid shape when tinted."""
import os
import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Capitalism", "Modern", "arrow.tga")
S, N = 8, 128                       # supersampling, final size
W = N * S


def poly(points):
    m = np.zeros((W, W), np.uint8)
    cv2.fillPoly(m, [np.array([(x * S, y * S) for x, y in points], np.int32)], 255)
    return m


def rounded(mask, radius):
    k = int(radius * S) | 1
    b = cv2.GaussianBlur(mask, (k, k), radius * S / 2.2)
    return (b > 127).astype(np.uint8) * 255


tip, rw, notch, lw = (64, 6), (116, 118), (64, 86), (12, 118)
outer = rounded(poly([tip, rw, notch, lw]), 7)
# the inner shape: the same arrowhead pulled in by the outline width
inner_pts = []
cx, cy = 64, 80
for x, y in (tip, rw, notch, lw):
    inner_pts.append((cx + (x - cx) * 0.80, cy + (y - cy) * 0.80))
inner = rounded(poly(inner_pts), 5)
left = np.zeros((W, W), np.uint8)
left[:, : W // 2] = 255
img = np.zeros((W, W, 4), np.float32)
outline_a = outer.astype(np.float32) / 255
fill_a = inner.astype(np.float32) / 255
shade = np.where(left > 0, 0.80, 1.0).astype(np.float32)
for c in range(3):
    img[..., c] = outline_a * 0.06 * (1 - fill_a) + fill_a * shade
img[..., 3] = outline_a
small = cv2.resize(img, (N, N), interpolation=cv2.INTER_AREA)
small = np.clip(small * 255, 0, 255).astype(np.uint8)
# straight alpha: the colour of the soft edge is the outline colour, not black-premultiplied
bgra = cv2.cvtColor(small, cv2.COLOR_RGBA2BGRA)
cv2.imwrite(OUT.replace(".tga", ".png"), bgra)
from PIL import Image
Image.fromarray(small, "RGBA").save(OUT, format="TGA", rle=False)
# a preview with the tints the game uses
prev = np.zeros((N + 20, N * 3 + 40, 3), np.uint8)
prev[:] = (30, 26, 22)
for i, tint in enumerate(((0.35, 1.0, 0.35), (1.0, 0.82, 0.25), (1.0, 0.3, 0.25))):
    rgb = small[..., :3].astype(np.float32) / 255 * np.array(tint)
    a = small[..., 3:4].astype(np.float32) / 255
    x0 = 10 + i * (N + 10)
    region = prev[10:10 + N, x0:x0 + N].astype(np.float32)
    prev[10:10 + N, x0:x0 + N] = (region * (1 - a) + rgb[..., ::-1] * 255 * a).astype(np.uint8)
cv2.imwrite(os.path.join(HERE, "data", "arrow_preview.png"), cv2.resize(prev, None, fx=2, fy=2, interpolation=cv2.INTER_NEAREST))
print("ok", os.path.getsize(OUT))
