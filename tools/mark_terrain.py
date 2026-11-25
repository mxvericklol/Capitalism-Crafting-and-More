"""Marks the mountains and cliffs in a captured map image (a test of the reading the router could use for zones that have no hand-marked network).
mountain: dense short ridge strokes (the peaks).  cliff: the heaviest, wall-like runs of them (long, narrow bands of dense ridge).
Usage: mark_terrain.py <in.png> <out.png>"""
import sys, cv2, numpy as np

a = cv2.imread(sys.argv[1])
h, w = a.shape[:2]
hsv = cv2.cvtColor(a, cv2.COLOR_BGR2HSV)
H, S, V = [hsv[..., i].astype(np.float32) for i in range(3)]
# ridge strokes: dark dashes on the lighter ground
bg = cv2.GaussianBlur(V, (0, 0), 5)
stroke = ((bg - V > 20) & (H >= 4) & (H <= 24) & (V > 35)).astype(np.uint8)
stroke = cv2.morphologyEx(stroke, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
# roads and shores are long thin lines, dotted roads and text are specks: a ridge stroke is a short dash, and a crowd of them a compact clump
n, lab, st, _ = cv2.connectedComponentsWithStats(stroke, connectivity=8)
keep = np.zeros(stroke.shape, np.float32)
for i in range(1, n):
    x, y, bw, bh, area = st[i]
    fill = area / float(bw * bh + 1)
    long_thin = max(bw, bh) > 90 and fill < 0.2           # a road edge or a shore
    if area >= 10 and not long_thin:
        keep[lab == i] = 1.0
dens = cv2.GaussianBlur(keep, (0, 0), w * 0.011)
k = lambda n: cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (n, n))
mount = (dens > 0.105).astype(np.uint8)
mount = cv2.morphologyEx(mount, cv2.MORPH_CLOSE, k(25))
mount = cv2.morphologyEx(mount, cv2.MORPH_OPEN, k(17))
# a cliff is a wall: a narrow band of ridge (a broad mass of it is a mountain range)
broad = cv2.morphologyEx(mount, cv2.MORPH_OPEN, k(61))
thin = ((mount > 0) & (broad == 0)).astype(np.uint8)
thin = cv2.morphologyEx(thin, cv2.MORPH_OPEN, k(9))
n, lab, st, _ = cv2.connectedComponentsWithStats(thin, connectivity=8)
cliff = np.zeros_like(thin)
for i in range(1, n):
    x, y, bw, bh, area = st[i]
    if max(bw, bh) >= 130 and area >= 2500:
        cliff[lab == i] = 1
cliff = cv2.dilate(cliff, k(5))
mount = np.where(cliff > 0, 0, mount).astype(np.uint8)
out = a.copy()
ov = out.copy()
ov[mount > 0] = (60, 120, 255)                    # orange: mountains
out = cv2.addWeighted(ov, 0.42, out, 0.58, 0)
cl = cliff > 0
ov = out.copy()
ov[cl] = (0, 0, 0)
out = cv2.addWeighted(ov, 0.72, out, 0.28, 0)
for m, col in ((mount, (30, 90, 230)), (cliff, (0, 0, 0))):
    cs, _ = cv2.findContours(m.astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cs = [c for c in cs if cv2.contourArea(c) > 400]
    cv2.drawContours(out, cs, -1, col, 2)
cv2.rectangle(out, (10, 10), (330, 78), (255, 255, 255), -1)
cv2.rectangle(out, (20, 20), (44, 36), (60, 120, 255), -1)
cv2.putText(out, "mountains", (54, 34), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 0, 0), 1, cv2.LINE_AA)
cv2.rectangle(out, (20, 46), (44, 62), (0, 0, 0), -1)
cv2.putText(out, "cliffs (wall-like bands)", (54, 60), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (0, 0, 0), 1, cv2.LINE_AA)
cv2.imwrite(sys.argv[2], out)
print("mountain %.0f%%  cliff %.1f%%" % (100 * (mount > 0).mean(), 100 * cl.mean()))
