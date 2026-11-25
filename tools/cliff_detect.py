"""Finds the super-cliffs of a 2D zone map: the dark hatched walls (the Shrine of Aviana kind), which the map draws as a curtain of short parallel vertical
dashes hanging from a rim. Mountains are drawn with diagonal '^' strokes, so only a cliff has crowds of near-vertical dashes.
Learned from the Shrine of Aviana wall (the user's sample, found in the Hyjal capture) and checked on the rest of that zone.
detect(img) -> uint8 mask (1 = cliff). Sizes are relative to a 1379 px wide capture."""
import cv2, numpy as np

def detect(img, top_hidden=0.0, density=0.06, min_area=2200):
    h, w = img.shape[:2]
    sc = w / 1379.0
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    H, S, V = [hsv[..., i].astype(np.float32) for i in range(3)]
    bg = cv2.GaussianBlur(V, (0, 0), max(2.0, 5 * sc))
    stroke = ((bg - V > 16) & (H >= 4) & (H <= 24) & (V > 35)).astype(np.uint8)
    kh, kw = max(5, int(round(9 * sc))), max(1, int(round(2 * sc)))
    vert = cv2.morphologyEx(stroke, cv2.MORPH_OPEN, np.ones((kh, kw), np.uint8))   # near-vertical dashes only
    # a river bank or a road edge is a long continuous line; a cliff's dashes are short
    n0, lab0, st0, _ = cv2.connectedComponentsWithStats(vert, connectivity=8)
    for i in range(1, n0):
        if st0[i, 3] > 34 * sc or st0[i, 2] > 34 * sc:
            vert[lab0 == i] = 0
    edge = int(0.035 * w)                                                       # the border of a capture is the next zone's art, blurred
    vert[:, :edge] = 0; vert[:, w - edge:] = 0; vert[h - edge:, :] = 0; vert[:edge, :] = 0
    if top_hidden:
        vert[: int(h * top_hidden)] = 0
    d = cv2.GaussianBlur(vert.astype(np.float32), (0, 0), 8 * sc)
    m = (d > density).astype(np.uint8)
    k = lambda n: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (max(3, int(n * sc)) | 1,) * 2)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, k(15))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    out = np.zeros_like(m)
    for i in range(1, n):
        x, y, bw, bh, area = st[i]
        if area >= min_area * sc * sc and max(bw, bh) >= 70 * sc:
            out[lab == i] = 1
    return out

if __name__ == "__main__":
    import sys
    img = cv2.imread(sys.argv[1])
    m = detect(img, float(sys.argv[3]) if len(sys.argv) > 3 else 0.0)
    o = img.copy(); ov = o.copy(); ov[m > 0] = (0, 0, 0); o = cv2.addWeighted(ov, 0.6, o, 0.4, 0)
    cs, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cv2.drawContours(o, cs, -1, (0, 0, 255), 2)
    cv2.imwrite(sys.argv[2], o)
    print("cliff %.1f%%" % (100 * m.mean()))
