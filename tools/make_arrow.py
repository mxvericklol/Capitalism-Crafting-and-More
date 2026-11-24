"""Draws Capitalism/Modern/arrow.tga: the navigation arrow (white, pointing up; the game tints it by how far off course you are).
A folded arrowhead with soft corners, a white outline and a green fill; the left half is a little darker so it reads as a solid shape."""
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


tip, rw, notch, lw = (64, 14), (118, 114), (64, 90), (10, 114)
outer = rounded(poly([tip, rw, notch, lw]), 11)
# the inner shape: the same arrowhead pulled in by the outline width
inner_pts = []
cx, cy = 64, 80
for x, y in (tip, rw, notch, lw):
    inner_pts.append((cx + (x - cx) * 0.80, cy + (y - cy) * 0.80))
inner = rounded(poly(inner_pts), 8)
left = np.zeros((W, W), np.uint8)
left[:, : W // 2] = 255
img = np.zeros((W, W, 4), np.float32)
outline_a = outer.astype(np.float32) / 255
fill_a = inner.astype(np.float32) / 255
shade = np.where(left > 0, 0.80, 1.0).astype(np.float32)
# a white outline round a green fill (the colours are in the image: the game does not tint it)
GREEN = np.array([0.30, 0.86, 0.46], np.float32)
for c in range(3):
    img[..., c] = outline_a * 1.0 * (1 - fill_a) + fill_a * shade * GREEN[c]
img[..., 3] = outline_a
small = cv2.resize(img, (N, N), interpolation=cv2.INTER_AREA)
small = np.clip(small * 255, 0, 255).astype(np.uint8)
# straight alpha: the colour of the soft edge is the outline colour, not black-premultiplied
bgra = cv2.cvtColor(small, cv2.COLOR_RGBA2BGRA)
cv2.imwrite(OUT.replace(".tga", ".png"), bgra)
from PIL import Image
Image.fromarray(small, "RGBA").save(OUT, format="TGA", rle=False)
# a preview on a dark and a light ground
prev = np.zeros((N + 20, N * 2 + 30, 3), np.uint8)
prev[:, : N + 15] = (30, 26, 22)
prev[:, N + 15:] = (150, 130, 100)
a = small[..., 3:4].astype(np.float32) / 255
for i in range(2):
    x0 = 10 + i * (N + 10)
    region = prev[10:10 + N, x0:x0 + N].astype(np.float32)
    prev[10:10 + N, x0:x0 + N] = (region * (1 - a) + small[..., :3][..., ::-1].astype(np.float32) * a).astype(np.uint8)
cv2.imwrite(os.path.join(HERE, "data", "arrow_preview.png"), cv2.resize(prev, None, fx=3, fy=3, interpolation=cv2.INTER_NEAREST))
print("ok", os.path.getsize(OUT))
