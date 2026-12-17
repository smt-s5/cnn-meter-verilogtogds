"""Latih CNN kecil (NumPy murni), kuantisasi INT8, ekspor ROM Verilog dan data uji.
Jalankan dari folder utama:  python3 python/train_quantize.py
Opsional: foto digit meteran asli di data_asli/0 ... data_asli/9 (png/jpg)."""
import glob, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

rng = np.random.default_rng(42)
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# ---------- 1. Dataset: digit meteran sintetis (putih di atas hitam) ----------
GLYPH = [  # font 5x7
 "01110 10001 10011 10101 11001 10001 01110", "00100 01100 00100 00100 00100 00100 01110",
 "01110 10001 00001 00010 00100 01000 11111", "11110 00001 00001 01110 00001 00001 11110",
 "00010 00110 01010 10010 11111 00010 00010", "11111 10000 11110 00001 00001 10001 01110",
 "00110 01000 10000 11110 10001 10001 01110", "11111 00001 00010 00100 01000 01000 01000",
 "01110 10001 10001 01110 10001 10001 01110", "01110 10001 10001 01111 00001 00010 01100"]

def synth(d):
    g = np.array([[int(c) for c in r] for r in GLYPH[d].split()], np.uint8) * 255
    w, h = int(rng.integers(34, 47)), int(rng.integers(48, 61))       # ukuran acak
    im = Image.fromarray(g).resize((w, h), Image.NEAREST)
    cv = Image.new("L", (64, 64), 0)
    cv.paste(im, ((64 - w)//2 + int(rng.integers(-5, 6)), (64 - h)//2 + int(rng.integers(-3, 4))))
    cv = cv.rotate(float(rng.uniform(-8, 8)), Image.BILINEAR)          # kamera miring
    if rng.random() < 0.5: cv = cv.filter(ImageFilter.MaxFilter(3))    # goresan tebal
    cv = cv.filter(ImageFilter.GaussianBlur(float(rng.uniform(0, 2))))  # blur
    a = np.asarray(cv.resize((8, 8), Image.BOX), np.float32) / 255
    a = a / max(a.max(), 1e-3) * rng.uniform(0.6, 1.0) + rng.uniform(0, 0.15)  # pencahayaan
    a += rng.normal(0, 0.04, a.shape)                                  # noise
    return np.clip(a, 0, 1)

def make(n_per):
    X = np.array([synth(d) for d in range(10) for _ in range(n_per)], np.float32)
    y = np.repeat(np.arange(10), n_per)
    return X, y

def load_real():
    X, y = [], []
    for d in range(10):
        for f in sorted(glob.glob(os.path.join(ROOT, "data_asli", str(d), "*"))):
            a = np.asarray(Image.open(f).convert("L").resize((8, 8), Image.BOX), np.float32)/255
            if a.mean() > 0.5: a = 1 - a                               # samakan jadi putih di hitam
            a = (a - a.min()) / max(a.max() - a.min(), 1e-3)
            X.append(a); y.append(d)
    return np.array(X, np.float32).reshape(-1, 8, 8), np.array(y, int)

Xtr, ytr = make(2000)
Xte, yte = make(300)
Xr, yr = load_real()
if len(yr):
    idx = rng.permutation(len(yr)); cut = int(0.8*len(yr))
    Xtr = np.concatenate([Xtr] + [Xr[idx[:cut]]]*5); ytr = np.concatenate([ytr] + [yr[idx[:cut]]]*5)
    Xr, yr = Xr[idx[cut:]], yr[idx[cut:]]        # 20% sisanya khusus uji

# ---------- 2. Model: Conv3x3(4) -> ReLU -> MaxPool2 -> FC(10) ----------
def patches(X):   # (N,6,6,9)
    return np.lib.stride_tricks.sliding_window_view(X, (3, 3), axis=(1, 2)).reshape(len(X), 6, 6, 9)

def forward(P, p):
    W1, b1, W2, b2 = p
    z = P @ W1.T + b1                                   # (N,6,6,4)
    a = np.maximum(z, 0)
    blk = a.reshape(len(P), 3, 2, 3, 2, 4).transpose(0, 1, 3, 5, 2, 4).reshape(len(P), 3, 3, 4, 4)
    pool = blk.max(-1)                                  # (N,3,3,4)
    flat = pool.transpose(0, 3, 1, 2).reshape(len(P), 36)   # urutan: filter, baris, kolom
    return z, blk, pool, flat, flat @ W2.T + b2

def grads(P, y, p):
    W1, b1, W2, b2 = p; n = len(y)
    z, blk, pool, flat, out = forward(P, p)
    e = np.exp(out - out.max(1, keepdims=True)); e /= e.sum(1, keepdims=True)
    e[np.arange(n), y] -= 1; e /= n
    gW2, gb2 = e.T @ flat, e.sum(0)
    gpool = (e @ W2).reshape(n, 4, 3, 3).transpose(0, 2, 3, 1)
    gblk = gpool[..., None] * (np.arange(4) == blk.argmax(-1)[..., None])
    ga = gblk.reshape(n, 3, 3, 4, 2, 2).transpose(0, 1, 4, 2, 5, 3).reshape(n, 6, 6, 4)
    gz = ga * (z > 0)
    return [np.einsum("nijf,nijk->fk", gz, P), gz.sum((0, 1, 2)), gW2, gb2]

p = [rng.normal(0, 0.3, (4, 9)), np.zeros(4), rng.normal(0, 0.15, (10, 36)), np.zeros(10)]
m = [0*x for x in p]; v = [0*x for x in p]; t = 0
Ptr, Pte = patches(Xtr), patches(Xte)
for ep in range(40):
    idx = rng.permutation(len(ytr))
    lr = 0.01 if ep < 28 else 0.002
    for s in range(0, len(idx), 64):
        j = idx[s:s+64]; t += 1
        for i, g in enumerate(grads(Ptr[j], ytr[j], p)):
            g = g + 1e-4*p[i]
            m[i] = 0.9*m[i] + 0.1*g; v[i] = 0.999*v[i] + 0.001*g*g
            p[i] = p[i] - lr*(m[i]/(1-0.9**t)) / (np.sqrt(v[i]/(1-0.999**t)) + 1e-8)
    if ep % 10 == 9:
        print(f"epoch {ep+1}: akurasi float = {(forward(Pte, p)[-1].argmax(1) == yte).mean()*100:.2f}%")

# ---------- 3. Kuantisasi INT8 ----------
W1, b1, W2, b2 = p
to_px = lambda X: np.round(X*127).astype(np.int64)
s1, s2 = 127/np.abs(W1).max(), 127/np.abs(W2).max()
qW1, qW2 = np.round(W1*s1).astype(np.int64), np.round(W2*s2).astype(np.int64)
qb1 = np.round(b1*127*s1).astype(np.int64)
peak = np.percentile(forward(Ptr, p)[1], 99.9) * 127 * s1
SHIFT = max(int(np.ceil(np.log2(peak/127))), 0)
qb2 = np.round(b2 * (127*s1/2**SHIFT) * s2).astype(np.int64)

# ---------- 4. Golden model: integer saja, identik dengan RTL ----------
def golden(px):
    z = patches(px) @ qW1.T + qb1
    a = np.minimum(np.maximum(z, 0) >> SHIFT, 127)
    pool = a.reshape(len(px), 3, 2, 3, 2, 4).max(axis=(2, 4))
    return pool.transpose(0, 3, 1, 2).reshape(len(px), 36) @ qW2.T + qb2

acc_f = (forward(Pte, p)[-1].argmax(1) == yte).mean()*100
acc_q = (golden(to_px(Xte)).argmax(1) == yte).mean()*100
print(f"akurasi uji sintetis : float {acc_f:.2f}% | INT8 {acc_q:.2f}%  (shift={SHIFT})")
if len(yr):
    print(f"akurasi foto asli yang tidak dilatih (INT8): {(golden(to_px(Xr)).argmax(1) == yr).mean()*100:.2f}%")

# ---------- 5. Ekspor ----------
assert np.abs(qb1).max() < 2**22 and np.abs(qb2).max() < 2**22

def rom(name, vals, abits, width):
    s = [f"module {name} (input wire [{abits-1}:0] addr, output reg signed [{width-1}:0] data);",
         "  always @(*) begin", "    case (addr)"]
    for i, x in enumerate(vals):
        lit = f"{'-' if x < 0 else ''}{width}'sd{abs(int(x))}"
        s.append(f"      {abits}'d{i}: data = {lit};")
    s += [f"      default: data = {width}'sd0;", "    endcase", "  end", "endmodule", ""]
    return "\n".join(s)

with open(os.path.join(ROOT, "src", "weights_rom.v"), "w") as f:
    f.write("// DIBUAT OTOMATIS oleh python/train_quantize.py\n")
    f.write(rom("conv_w_rom", qW1.ravel(), 6, 8) + rom("conv_b_rom", qb1, 2, 24))
    f.write(rom("fc_w_rom", qW2.ravel(), 9, 8) + rom("fc_b_rom", qb2, 4, 24))
with open(os.path.join(ROOT, "src", "params.vh"), "w") as f:
    f.write(f"`define SHIFT {SHIFT}\n")

# 100 gambar uji, berurutan 0,1,..,9,0,1,..  (10 pertama dipakai demo FPGA)
sel = np.array([d*300 + k for k in range(10) for d in range(10)])
px = to_px(Xte[sel]); sc = golden(px)
def dump(fn, arr, digits):
    with open(os.path.join(ROOT, "data", fn), "w") as f:
        f.writelines(f"{int(x) & (16**digits-1):0{digits}x}\n" for x in np.ravel(arr))
dump("test_images.hex", px, 2)
dump("fpga_images.hex", px[:10], 2)
dump("expected.hex", sc.argmax(1), 1)
dump("labels.hex", yte[sel], 1)
dump("scores.hex", sc, 6)
print(f"100 gambar uji: {(sc.argmax(1) == yte[sel]).sum()} benar menurut golden model")
