"""Draws Capitalism/Modern/arrow_v3.tga: the navigation arrow, pointing up (the game rotates it). A slim arrowhead with a shallow notch and soft
corners, two-tone (the left side lighter) with a light-to-dark shade from the tip to the back, and a thin even outline. The colours are in the
image (emerald green); the game does not tint it."""
import os
import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Capitalism", "Modern", "arrow_v3.tga")
S, N = 8, 128
W = N * S


def poly(points):
    m = np.zeros((W, W), np.uint8)
    cv2.fillPoly(m, [np.array([(x * S, y * S) for x, y in points], np.int32)], 255)
    return m


def rounded(mask, radius):
    k = int(radius * S) | 1
    b = cv2.GaussianBlur(mask, (k, k), radius * S / 2.2)
    return (b > 127).astype(np.uint8) * 255


tip, rw, notch, lw = (64, 10), (103, 114), (64, 87), (25, 114)
shape = rounded(poly([tip, rw, notch, lw]), 9)
d = int(3.2 * S)                                        # the outline: an even ring round the shape
ring = cv2.dilate(shape, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * d + 1, 2 * d + 1)))
alpha = ring.astype(np.float32) / 255
inside = shape.astype(np.float32) / 255

ys, xs = np.mgrid[0:W, 0:W].astype(np.float32)
vert = np.clip((ys / S - 15) / 100.0, 0, 1)                      # 0 at the tip, 1 at the back
left = (xs / S) < 64
light = np.array([0.30, 0.74, 0.46], np.float32)                 # emerald, lit side
dark = np.array([0.11, 0.50, 0.30], np.float32)                  # emerald, shaded side
base = np.where(left[..., None], light, dark)
shade = (1.08 - 0.28 * vert)[..., None]
fill = np.clip(base * shade, 0, 1)
rim = np.array([0.90, 0.98, 0.93], np.float32)                   # the thin outline: almost white with a trace of green
img = np.zeros((W, W, 4), np.float32)
for c in range(3):
    img[..., c] = rim[c] * (1 - inside) + fill[..., c] * inside
img[..., 3] = alpha
small = cv2.resize(img, (N, N), interpolation=cv2.INTER_AREA)
small = np.clip(small * 255, 0, 255).astype(np.uint8)
from PIL import Image
Image.fromarray(small, "RGBA").save(OUT, format="TGA", rle=False)
# a preview at the size it is used (42 px) and big, on a dark and a light ground
def paste(canvas, x0, y0, size):
    img2 = cv2.resize(small, (size, size), interpolation=cv2.INTER_AREA)
    a = img2[..., 3:4].astype(np.float32) / 255
    reg = canvas[y0:y0 + size, x0:x0 + size].astype(np.float32)
    canvas[y0:y0 + size, x0:x0 + size] = (reg * (1 - a) + img2[..., :3][..., ::-1].astype(np.float32) * a).astype(np.uint8)
prev = np.zeros((150, 440, 3), np.uint8)
prev[:, :220] = (30, 26, 22)
prev[:, 220:] = (150, 130, 100)
for i, x0 in enumerate((10, 230)):
    paste(prev, x0, 10, 128)
    paste(prev, x0 + 140 - 8 if False else x0 + 134, 10, 42)
    paste(prev, x0 + 134, 60, 60)
cv2.imwrite(os.path.join(HERE, "data", "arrow_preview.png"), cv2.resize(prev, None, fx=2, fy=2, interpolation=cv2.INTER_NEAREST))
print("ok", os.path.getsize(OUT))
