"""Learns what a mountain looks like from a map the user marked (data/test/rr_labels.npz: red = mountains, blue = steep ridges, aligned to
data/test/redridge.png) and marks the mountains of an image with it. Features are multi-scale: how crowded the dark ridge dashes are, their colour,
how busy the ground is. Flat coloured ground has none of them and is never a mountain. numpy only (no scikit)."""
import sys, os, cv2, numpy as np

def features(a):
    h, w = a.shape[:2]
    hsv = cv2.cvtColor(a, cv2.COLOR_BGR2HSV)
    H, S, V = [hsv[..., i].astype(np.float32) for i in range(3)]
    bg = cv2.GaussianBlur(V, (0, 0), 5)
    dark = np.clip(bg - V, 0, 80)
    stroke = ((bg - V > 20) & (H >= 4) & (H <= 24) & (V > 35)).astype(np.float32)
    n, lab, st, _ = cv2.connectedComponentsWithStats(stroke.astype(np.uint8), connectivity=8)
    longthin = np.zeros_like(stroke)
    for i in range(1, n):
        x, y, bw, bh, area = st[i]
        if max(bw, bh) > 90 and area / float(bw * bh + 1) < 0.2:
            longthin[lab == i] = 1
    s2 = stroke * (1 - longthin)
    gx = cv2.Sobel(V, cv2.CV_32F, 1, 0, ksize=3); gy = cv2.Sobel(V, cv2.CV_32F, 0, 1, ksize=3)
    f = []
    for sg in (5, 10, 20, 35):
        f.append(cv2.GaussianBlur(s2, (0, 0), sg))
        f.append(cv2.GaussianBlur(dark, (0, 0), sg) / 80.0)
    for sg in (8, 20):
        f.append(cv2.GaussianBlur(np.sqrt(gx * gx + gy * gy), (0, 0), sg) / 100.0)
        m = cv2.GaussianBlur(V, (0, 0), sg); f.append(np.sqrt(np.maximum(cv2.GaussianBlur(V * V, (0, 0), sg) - m * m, 0)) / 60.0)
        jxx = cv2.GaussianBlur(gx * gx, (0, 0), sg); jyy = cv2.GaussianBlur(gy * gy, (0, 0), sg); jxy = cv2.GaussianBlur(gx * gy, (0, 0), sg)
        f.append(np.sqrt((jxx - jyy) ** 2 + 4 * jxy ** 2) / (jxx + jyy + 1e-3))          # how one-directional the texture is
    f.append(cv2.GaussianBlur(S, (0, 0), 8) / 255.0)
    f.append(cv2.GaussianBlur(V, (0, 0), 8) / 255.0)
    f.append(cv2.GaussianBlur(np.where(S > 50, H, 30.0).astype(np.float32), (0, 0), 8) / 30.0)
    return np.stack(f, -1).astype(np.float32)

def fit(X, y, wts, iters=400, lr=0.5, l2=1e-3):
    mu, sd = X.mean(0), X.std(0) + 1e-6
    Z = (X - mu) / sd
    Z = np.hstack([Z, np.ones((len(Z), 1), np.float32)])
    wv = np.zeros(Z.shape[1], np.float32)
    for _ in range(iters):
        p = 1 / (1 + np.exp(-Z @ wv))
        g = Z.T @ ((p - y) * wts) / wts.sum() + l2 * wv
        wv -= lr * g
    return mu, sd, wv

def predict(F, model):
    mu, sd, wv = model
    Z = (F.reshape(-1, F.shape[-1]) - mu) / sd
    Z = np.hstack([Z, np.ones((len(Z), 1), np.float32)])
    return (1 / (1 + np.exp(-Z @ wv))).reshape(F.shape[:2])

def scores(P, truth, area, thr=0.5):
    pred = (P > thr) & area
    tp = (pred & truth & area).sum(); fp = (pred & ~truth & area).sum(); fn = (~pred & truth & area).sum()
    return tp / max(1, tp + fp), tp / max(1, tp + fn), tp / max(1, tp + fp + fn)

if __name__ == "__main__":
    a = cv2.imread("data/test/redridge.png")
    L = np.load("data/test/rr_labels.npz")
    red, blue, cov = L["red"], L["blue"], L["covered"]
    h, w = a.shape[:2]
    # the area the user marked: where their picture covers, inside the box round their shapes
    ys, xs = np.nonzero(red | blue)
    box = np.zeros((h, w), bool); box[max(0, ys.min() - 25):ys.max() + 25, max(0, xs.min() - 25):xs.max() + 25] = True
    area = box & cov
    F = features(a)
    near = cv2.dilate((red | blue).astype(np.uint8), np.ones((31, 31), np.uint8)) > 0     # the edge of a drawn shape is not exact
    pos = red & area & ~cv2.erode(red.astype(np.uint8), np.ones((9, 9), np.uint8)).astype(bool) == False
    pos = (cv2.erode(red.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0) & area
    neg = area & ~near
    rng = np.random.default_rng(1)
    def sample(mask, n):
        idx = np.flatnonzero(mask.ravel()); return rng.choice(idx, min(n, len(idx)), replace=False)
    def train(region):
        ip, ine = sample(pos & region, 20000), sample(neg & region, 20000)
        X = np.vstack([F.reshape(-1, F.shape[-1])[ip], F.reshape(-1, F.shape[-1])[ine]])
        y = np.concatenate([np.ones(len(ip)), np.zeros(len(ine))]).astype(np.float32)
        return fit(X, y, np.ones(len(y), np.float32))
    xx = np.tile(np.arange(w), (h, 1))
    left, right = xx < 640, xx >= 640
    for nm, tr, te in (("train left, test right", left, right), ("train right, test left", right, left)):
        P = predict(F, train(tr))
        print(nm, "precision %.2f recall %.2f IoU %.2f" % scores(P, red, area & te & ~(near & ~red)))
    model = train(np.ones((h, w), bool))
    P = predict(F, model)
    print("all", "precision %.2f recall %.2f IoU %.2f" % scores(P, red, area & ~(near & ~red)))
    np.save("data/test/rr_prob.npy", P)
