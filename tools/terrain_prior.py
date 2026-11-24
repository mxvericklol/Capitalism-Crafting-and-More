"""Reads the 2D zone maps (tools/data/maps/<zone id>.jpg, the Wowhead 'original' maps) and works out where the ground is hard to cross:
  mountain  - dense brown ridge strokes: peaks that are not crossed (paths between them are found by the routing)
  road      - thin light lines: always walkable, and the way through a zone
The result is a grid of 250 x 250 cells per zone (the same grid as the recorded terrain data), saved as tools/data/terrain_prior.json."""
import json, os, sys
import cv2
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
MAPS = os.path.join(HERE, "data", "maps")
GRID = 250


def analyse(path, debug=None):
    img = cv2.imread(path)
    h, w = img.shape[:2]
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    H, S, V = hsv[..., 0].astype(np.int32), hsv[..., 1].astype(np.int32), hsv[..., 2].astype(np.int32)
    # ridge strokes: dark brown
    ridge = ((H >= 4) & (H <= 24) & (S >= 70) & (V <= 165) & (V >= 25)).astype(np.float32)
    dens = cv2.GaussianBlur(ridge, (0, 0), sigmaX=w * 0.010)
    # roads: thin and brighter than the ground around them, cream coloured
    gray = V.astype(np.float32)
    bg = cv2.GaussianBlur(gray, (0, 0), sigmaX=6)
    top = gray - bg
    road = ((top > 16) & (S >= 35) & (S <= 150) & (V >= 150) & (H >= 10) & (H <= 30)).astype(np.uint8)
    road = cv2.morphologyEx(road, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    n, lab, stats, _ = cv2.connectedComponentsWithStats(road, connectivity=8)
    keep = np.zeros_like(road)
    for i in range(1, n):
        x, y, bw, bh, area = stats[i]
        longest = max(bw, bh)
        if area >= 30 and longest >= 28 and area / (bw * bh + 1) < 0.5:          # long and thin: not an icon
            keep[lab == i] = 1
    return img, dens, keep


def cells(dens, road):
    d = cv2.resize(dens, (GRID, GRID), interpolation=cv2.INTER_AREA)
    r = cv2.resize(road.astype(np.float32), (GRID, GRID), interpolation=cv2.INTER_AREA)
    return d, r


if __name__ == "__main__":
    ids = sys.argv[1:] or [f[:-4] for f in os.listdir(MAPS) if f.endswith(".jpg")]
    for zid in ids:
        img, dens, road = analyse(os.path.join(MAPS, zid + ".jpg"))
        out = img.copy()
        mt = dens > 0.20
        out[mt] = (0.5 * out[mt] + 0.5 * np.array([0, 0, 255])).astype(np.uint8)
        out[road > 0] = (255, 120, 0)
        cv2.imwrite(os.path.join(MAPS, "..", "debug_%s.png" % zid), out)
        print(zid, "mountain %.0f%%" % (100 * mt.mean()), "road px", int(road.sum()))
