"""Shows what build_terrain_prior.py reads from a zone map: mountains in red tints, roads in cyan. Usage: preview_prior.py <map.jpg> <out.png>"""
import sys, os, cv2, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_terrain_prior as B
img = cv2.imread(sys.argv[1])
dens, road = B.analyse(sys.argv[1])
code = B.grid(dens, road)
h, w = img.shape[:2]
big = cv2.resize(code, (w, h), interpolation=cv2.INTER_NEAREST)
ov = img.copy()
for c, col in ((1, (60, 200, 255)), (2, (40, 120, 255)), (3, (30, 30, 220)), (4, (255, 230, 0))):
    ov[big == c] = (0.45 * ov[big == c] + 0.55 * np.array(col)).astype(np.uint8)
cv2.imwrite(sys.argv[2], ov)
print("mountain %.0f%% road %.1f%%" % (100 * ((code >= 1) & (code <= 3)).mean(), 100 * (code == 4).mean()))
