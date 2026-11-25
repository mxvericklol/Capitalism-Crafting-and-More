"""The terrain prior for a zone whose map art is Forever's own (captured from the game's world map), not Wowhead's.
The in-game art is lighter than Wowhead's, so the ridge strokes are read with a higher brightness limit, and a road only counts on open ground
(the light hills round the zone look like road otherwise). Usage: forever_prior.py <zone id> [preview.png]"""
import os, sys, cv2, numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_terrain_prior as B

TOP_HIDDEN = 0.085      # the top of a captured map is behind the window bar and a hover label: the rim of the zone, all mountain


def analyse(path, vmax=150):
    img = cv2.imread(path)
    h, w = img.shape[:2]
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    H, S, V = hsv[..., 0].astype(np.int32), hsv[..., 1].astype(np.int32), hsv[..., 2].astype(np.int32)
    ridge = ((S >= 150) & (V <= vmax) & (V >= 40) & (H >= 11) & (H <= 20)).astype(np.float32)
    ridge[: int(h * TOP_HIDDEN)] = 1.0
    dens = cv2.GaussianBlur(ridge, (0, 0), sigmaX=w * 0.009)
    Vf = V.astype(np.float32)
    bg = cv2.GaussianBlur(Vf, (0, 0), sigmaX=7)
    m = ((Vf - bg > 9) & (S >= 45) & (S <= 140) & (V >= 128) & (H >= 14) & (H <= 24)).astype(np.uint8)
    m[: int(h * TOP_HIDDEN)] = 0
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    road = np.zeros_like(m)
    open_ground = cv2.GaussianBlur(ridge, (0, 0), sigmaX=w * 0.012) < 0.10
    for i in range(1, n):
        x, y, bw, bh, a = st[i]
        if a >= 40 and max(bw, bh) >= 30 and a / (bw * bh + 1) < 0.45:
            comp = lab == i
            if open_ground[comp].mean() > 0.7:        # a road runs over open ground
                road[comp] = 1
    # flat grass beside the roads is open ground: the yellow-green flats (by colour) that touch a road or an area drawn by hand
    # (data/forever/<zone>_walk.png: a mask of the ground a player said is walkable), and those areas themselves
    drawn = os.path.join(os.path.dirname(path), os.path.splitext(os.path.basename(path))[0] + "_walk.png")
    walk = (cv2.imread(drawn, 0) > 0) if os.path.exists(drawn) else np.zeros((h, w), bool)
    if walk.shape != (h, w):
        walk = cv2.resize(walk.astype(np.uint8), (w, h), interpolation=cv2.INTER_NEAREST) > 0
    g = ((H >= 21) & (H <= 34) & (V >= 165) & (S >= 70)).astype(np.float32)
    g[: int(h * TOP_HIDDEN)] = 0
    grass = (cv2.GaussianBlur(g, (0, 0), 3.5) > 0.55).astype(np.uint8)
    grass = cv2.morphologyEx(grass, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    near = cv2.dilate((road > 0).astype(np.uint8) | walk.astype(np.uint8), np.ones((25, 25), np.uint8))
    n2, lab2, st2, _ = cv2.connectedComponentsWithStats(grass)
    flat = walk.copy()
    for i in range(1, n2):
        if st2[i, 4] >= 500 and (near[lab2 == i] > 0).mean() > 0.3:
            flat |= (lab2 == i)
    flat = cv2.morphologyEx(flat.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8)) > 0
    dens[flat] = 0.0
    return dens, road


if __name__ == "__main__":
    zone = int(sys.argv[1])
    path = os.path.join(HERE, "data", "forever", "%d.jpg" % zone)
    dens, road = analyse(path)
    code = B.grid(dens, road)
    print("mountain %.0f%% road %.1f%%" % (100 * ((code >= 1) & (code <= 3)).mean(), 100 * (code == 4).mean()))
    if len(sys.argv) > 2:
        img = cv2.imread(path)
        h, w = img.shape[:2]
        big = cv2.resize(code, (w, h), interpolation=cv2.INTER_NEAREST)
        for c, col in ((1, (60, 200, 255)), (2, (40, 120, 255)), (3, (30, 30, 220)), (4, (255, 230, 0))):
            img[big == c] = (0.5 * img[big == c] + 0.5 * np.array(col)).astype(np.uint8)
        cv2.imwrite(sys.argv[2], img)
    np.save(os.path.join(HERE, "data", "forever", "%d_code.npy" % zone), code)


def finish(path, code):
    """A zone with a hand-marked network (data/forever/<zone>_net.npz, drawn over the captured map and lined up with it): the roads, the areas that
    join a road (the only ground a player can reach), and the cliffs. Everything else is mountain (a player cannot cross it), cliffs are walls."""
    net = path[:-4] + "_net.npz"
    if not os.path.exists(net):
        return code
    N = np.load(net)
    G = B.G

    def cells(m, frac):
        return cv2.resize(m.astype(np.float32), (G, G), interpolation=cv2.INTER_AREA) >= frac

    road, pink, cliff = cells(N["road"], 0.10), cells(N["pink"], 0.35), cells(N["cliff"], 0.30)
    drawn = os.path.splitext(path)[0] + "_walk.png"
    flats = cells(cv2.imread(drawn, 0) > 0, 0.35) if os.path.exists(drawn) else np.zeros((G, G), bool)
    walk = road | pink | flats
    out = code.copy()
    out[out == 4] = 2                     # the roads read from the art are replaced by the ones drawn
    out[(~walk) & (out < 2)] = 2          # ground that is not on the network: mountain
    out[walk] = 0
    out[road] = 4
    out[cliff & ~road] = 5                # a cliff is a wall (the road is never taken through one)
    # the dark hatched cliffs of the map (the Shrine of Aviana kind: tools/cliff_detect.py) are walls too, wherever they are, except on ground that is
    # flat and coloured (the user's rule: flat coloured land is always walkable)
    import cliff_detect
    img = cv2.imread(path)
    found = cliff_detect.detect(img, top_hidden=TOP_HIDDEN, density=0.06)
    found = cv2.resize(found.astype(np.float32), (G, G), interpolation=cv2.INTER_AREA) >= 0.30
    out[found & ~walk & ~road] = 5
    return out

