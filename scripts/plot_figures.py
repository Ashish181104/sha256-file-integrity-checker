#!/usr/bin/env python3
"""Plot the figures in docs/images/ (SVG).

* block_diagram, core_fsm : illustrative diagrams (drawn, not tool output)
* padding_hello           : expected padding per FIPS 180-4 (computed)
* latency                 : cycle counts from sim/latency_no_bubbles.log
Waveforms are the original Vivado screenshots in docs/vivado/.
"""
import html
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

OUT = os.path.join(ROOT, "docs", "images")
os.makedirs(OUT, exist_ok=True)
SANS = "Segoe UI, Helvetica, Arial, sans-serif"
MONO = "Consolas, Menlo, DejaVu Sans Mono, monospace"
INK, MUT = "#1b2430", "#5b6570"
COL = {"in": ("#e3f1ee", "#1e7a72"), "buf": ("#fbeee2", "#c2702d"), "core": ("#e8eef8", "#2f5d9e"),
       "out": ("#f3e8f2", "#7b3f74"), "sub": ("#ffffff", "#2f5d9e")}


def svg(w, h, body, title, note=None):
    if note:
        h += 24
        body += f'<text x="12" y="{h-9}" font-family="Segoe UI, Helvetica, Arial, sans-serif" font-size="11.5" font-style="italic" fill="#7a8490">{html.escape(note)}</text>'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" aria-label="{html.escape(title)}">'
            f'<title>{html.escape(title)}</title><rect width="{w}" height="{h}" fill="#ffffff"/>'
            '<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
            f'<path d="M0 0L10 5L0 10z" fill="{INK}"/></marker></defs>' + body + "</svg>")


def box(x, y, w, h, kind, title, sub=None, r=8, tsize=15):
    f, s = COL[kind]
    o = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{f}" stroke="{s}" stroke-width="1.6"/>'
    if sub:
        o += f'<text x="{x+w/2}" y="{y+h/2-6}" text-anchor="middle" font-family="{SANS}" font-size="{tsize}" font-weight="700" fill="{INK}">{html.escape(title)}</text>'
        for i, line in enumerate(sub.split("\n")):
            o += f'<text x="{x+w/2}" y="{y+h/2+14+i*16}" text-anchor="middle" font-family="{SANS}" font-size="12.5" fill="{MUT}">{html.escape(line)}</text>'
    else:
        o += f'<text x="{x+w/2}" y="{y+h/2+5}" text-anchor="middle" font-family="{SANS}" font-size="{tsize}" font-weight="700" fill="{INK}">{html.escape(title)}</text>'
    return o


def arrow(d, label=None, lx=0, ly=0, anchor="middle", color=INK):
    o = f'<path d="{d}" fill="none" stroke="{color}" stroke-width="1.6" marker-end="url(#a)"/>'
    if label:
        o += f'<text x="{lx}" y="{ly}" text-anchor="{anchor}" font-family="{SANS}" font-size="12.5" fill="#a65616" font-weight="600">{html.escape(label)}</text>'
    return o


def text(x, y, s, size=13, anchor="start", color=INK, weight="400", fam=SANS):
    return f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-family="{fam}" font-size="{size}" font-weight="{weight}" fill="{color}">{html.escape(s)}</text>'


# --------------------------------------------------------------------------- 1. block diagram
def block_diagram():
    W, H = 1470, 620
    b = '<g transform="translate(70,0)">' + f'<rect x="110" y="40" width="1070" height="555" rx="10" fill="none" stroke="#c2702d" stroke-width="1.4" stroke-dasharray="7 5"/>'
    b += text(124, 62, "sha256_file_integrity_top", 15, color="#a65616", weight="700", fam=MONO)
    b += box(140, 120, 200, 86, "in", "File input controller", "AXI4-Stream gate\n1 byte / clock")
    b += box(400, 120, 210, 86, "in", "Padding engine", "0x80, zeros, 64-bit length\npacks 4 bytes -> 32-bit word")
    b += box(400, 275, 210, 80, "buf", "Message buffer", "2 x 512-bit ping-pong\n(LUT-RAM or BRAM)")
    b += box(400, 420, 210, 76, "buf", "Block controller", "which half is full / free")
    # core
    b += f'<rect x="680" y="95" width="330" height="410" rx="10" fill="{COL["core"][0]}" stroke="{COL["core"][1]}" stroke-width="1.6"/>'
    b += text(845, 120, "SHA-256 core  (68 clocks / block)", 15, "middle", "#2f5d9e", "700")
    subs = [("Round controller", "FSM + round counter t"), ("Constants ROM", "K[0..63]"), ("Message schedule", "W[t], 16-word ring"),
            ("Round function", "Σ0 Σ1 Ch Maj, T1 T2"), ("Compression state", "a..h, p = h+K+W"), ("Final accumulator", "H0..H7 = digest")]
    for i, (t, s) in enumerate(subs):
        b += box(695 + (i % 2) * 160, 138 + (i // 2) * 120, 150, 104, "sub", t, s, tsize=13.5)
    b += box(1050, 120, 160, 86, "out", "Digest comparator", "256-bit XOR / OR\n1 fixed clock")
    b += box(1050, 300, 160, 110, "out", "Status controller", "4-state FSM\nbusy, done, error")
    # ports
    b += text(-60, 150, "s_axis_tdata[7:0]", 12, fam=MONO) + text(-60, 166, "tvalid tlast tkeep", 12, fam=MONO)
    b += arrow("M70 163H138")
    b += text(-60, 72, "ref_digest[255:0]", 12, fam=MONO)
    b += text(-60, 576, "start", 12, fam=MONO)
    b += text(-60, 198, "s_axis_tready", 12, fam=MONO)
    b += f'<path d="M140 192H72" fill="none" stroke="{INK}" stroke-width="1.6" marker-end="url(#a)"/>'
    # arrows
    b += arrow("M340 163H398", "bytes", 369, 155)
    b += arrow("M505 206V273", "32-bit words", 512, 245, "start")
    b += arrow("M610 315H678", "words", 644, 307)
    b += arrow("M400 185H378V458H398", "commit / wr_ready", 372, 330, "end")
    b += f'<path d="M505 418V357" fill="none" stroke="{INK}" stroke-width="1.6" marker-end="url(#a)" marker-start="url(#a)"/>' + text(512, 392, "bank", 12.5, color="#a65616", weight="600")
    b += arrow("M610 458H678", "blk_avail / release", 644, 450)
    b += arrow("M1010 163H1048", "digest", 1036, 182)
    b += arrow("M1010 355H1048", "msg_final", 1029, 378)
    b += arrow("M1130 298V208", "compare", 1137, 258, "start")
    b += arrow("M-60 82H1130V118")  # ref_digest
    b += arrow("M-20 584H1130V412")  # start
    b += text(1138, 560, "start_accept → input, padding, core (H ← IV), comparator", 12, "end", MUT)
    # outputs
    b += arrow("M1210 163H1250") + text(1256, 168, "match", 13, fam=MONO, weight="700")
    b += arrow("M1030 163V100H1250") + text(1256, 104, "digest[255:0]", 13, fam=MONO, weight="700")
    b += arrow("M1210 340H1250") + text(1256, 336, "done", 13, fam=MONO, weight="700") + text(1256, 352, "busy", 13, fam=MONO, weight="700") + text(1256, 368, "error[2:0]", 13, fam=MONO, weight="700")
    b += "</g>"
    open(f"{OUT}/block_diagram.svg", "w").write(svg(W, H, b, "SHA-256 file-integrity checker block diagram", "Illustrative diagram (drawn from the RTL, not tool output)"))


# --------------------------------------------------------------------------- 2. core FSM
def core_fsm():
    W, H = 1180, 440
    xs = {"IDLE": 90, "P0": 280, "P1": 420, "P2": 560, "RND": 760, "UPD": 990}
    y = 150
    b = ""
    for n, x in xs.items():
        f, s = COL["core"] if n not in ("IDLE",) else ("#f2f3f5", "#5b6570")
        b += f'<circle cx="{x}" cy="{y}" r="44" fill="{f}" stroke="{s}" stroke-width="2"/>' + text(x, y + 6, n, 17, "middle", weight="700")
    order = list(xs)
    for a_, c_ in zip(order, order[1:]):
        b += arrow(f"M{xs[a_]+46} {y}H{xs[c_]-48}")
    b += text(185, y - 10, "blk_avail", 12.5, "middle", "#a65616", "600")
    b += arrow(f"M{xs['RND']-20} {y-42}C{xs['RND']-40} {y-110} {xs['RND']+40} {y-110} {xs['RND']+20} {y-42}") + text(xs['RND'], y - 96, "t < 63:  t ← t+1  (one round per clock)", 12.5, "middle", "#a65616", "600")
    b += text(875, y - 10, "t = 63", 12.5, "middle", "#a65616", "600")
    b += arrow(f"M{xs['UPD']-20} {y+40}C{xs['UPD']-40} {y+175} {xs['P0']+40} {y+175} {xs['P0']+18} {y+42}") + text(640, y + 158, "blk_avail_next: next block already waiting (back-to-back)", 12.5, "middle", "#a65616", "600")
    b += arrow(f"M{xs['UPD']+40} {y+22}C{xs['UPD']+130} {y+110} {xs['UPD']+110} {y+215} 640 {y+212}C250 {y+210} {xs['IDLE']} {y+170} {xs['IDLE']} {y+46}") + text(1085, y + 190, "else (no block waiting)", 12.5, "middle", "#a65616", "600")
    labels = {"P0": "read M[0]", "P1": "read M[1], K[0]", "P2": "a..h ← H\np ← H7+K0+W0", "RND": "round t = 0..63\nW[t+2], K[t+2]", "UPD": "H ← H + a..h\nrelease half"}
    for n, l in labels.items():
        for i, line in enumerate(l.split("\n")):
            b += text(xs[n], y + 64 + i * 15, line, 12, "middle", MUT)
    # cycle bar
    segs = [("P0", 1), ("P1", 1), ("P2", 1), ("64 rounds", 64), ("UPD", 1)]
    x0, w0 = 120, 940
    tot = 68
    x = x0
    for i, (n, c) in enumerate(segs):
        ww = max(c / tot * w0, 34)
        if n == "64 rounds":
            ww = w0 - 4 * 34
        b += f'<rect x="{x}" y="390" width="{ww}" height="26" fill="{"#e8eef8" if c > 1 else "#fbeee2"}" stroke="#2f5d9e" stroke-width="1"/>' + text(x + ww / 2, 408, n, 12, "middle", weight="600")
        x += ww
    b += text(x0 - 10, 408, "68 clocks", 13, "end", weight="700")
    open(f"{OUT}/core_fsm.svg", "w").write(svg(W, H, b, "SHA-256 core round-controller state machine", "Illustrative diagram (drawn from the RTL, not tool output); state names and timing as in rtl/sha256_round_controller.v"))


# --------------------------------------------------------------------------- 3. padding
def padding():
    W, H = 1100, 400
    data = list(b"hello world")
    L = len(data)
    blk = data + [0x80] + [0] * ((55 - L) % 64) + list((8 * L).to_bytes(8, "big"))
    b = text(20, 32, "Padded block for hello.txt (11 bytes → 1 block of 64 bytes)", 16, weight="700")
    cw, ch, x0, y0 = 60, 34, 120, 60
    for w in range(16):
        r, c = divmod(w, 4)
        bx = x0 + c * (4 * cw + 20)
        by = y0 + r * (ch + 26)
        if c == 0:
            pass
        b += text(bx, by - 6, f"word {w}", 11, color=MUT)
        for k in range(4):
            i = 4 * w + k
            v = blk[i]
            if i < L:
                f, s, lab = "#e3f1ee", "#1e7a72", f"{v:02x} '{chr(v) if v != 32 else '␣'}'"
            elif i == L:
                f, s, lab = "#fde7d3", "#c2702d", "80"
            elif i < 56:
                f, s, lab = "#f2f3f5", "#9aa3ad", "00"
            else:
                f, s, lab = "#f3e8f2", "#7b3f74", f"{v:02x}"
            b += f'<rect x="{bx+k*cw}" y="{by}" width="{cw-3}" height="{ch}" rx="4" fill="{f}" stroke="{s}"/>' + text(bx + k * cw + (cw - 3) / 2, by + 22, lab, 12, "middle", fam=MONO)
    leg = [("#e3f1ee", "#1e7a72", "file bytes (11)"), ("#fde7d3", "#c2702d", "0x80 end marker"), ("#f2f3f5", "#9aa3ad", "zero fill (44)"), ("#f3e8f2", "#7b3f74", "length in bits: 88 = 0x58 (8 bytes)")]
    for i, (f, s, t) in enumerate(leg):
        b += f'<rect x="{120+i*240}" y="312" width="18" height="18" rx="3" fill="{f}" stroke="{s}"/>' + text(144 + i * 240, 326, t, 13)
    b += text(120, 368, "Padding FSM:  IDLE → DATA → PAD80 → ZERO (until pos = 56) → LEN (8 bytes) → IDLE      zeros k = (55 − L) mod 64,   blocks N = ⌊(L+8)/64⌋ + 1", 13, color=MUT)
    open(f"{OUT}/padding_hello.svg", "w").write(svg(W, H, b, "SHA-256 padding of hello.txt", "Expected padding per FIPS 180-4 (computed); the RTL padding engine is checked word-for-word against this by tb/tb_sha256_padding.v"))


# --------------------------------------------------------------------------- 5. latency plot
def latency():
    pts = []
    for line in open(os.path.join(ROOT, "sim", "latency_no_bubbles.log")):
        m = re.search(r"RESULT (\S+) len=(\d+) .* cycles=(\d+)", line)
        if m:
            Lb, cyc = int(m.group(2)), int(m.group(3))
            pts.append(((Lb + 8) // 64 + 1, cyc, Lb))
    W, H = 760, 400
    xmax = max(p[0] for p in pts) + 3
    ymax = max(p[1] for p in pts) * 1.08
    X = lambda n: 80 + n / xmax * (W - 110)
    Y = lambda c: H - 55 - c / ymax * (H - 100)
    b = text(16, 26, "Latency grows linearly with file size: cycles ≈ 68·N + 69  (N = 512-bit blocks)", 15, weight="700")
    for gy in range(0, int(ymax), 1000):
        b += f'<line x1="80" x2="{W-30}" y1="{Y(gy):.1f}" y2="{Y(gy):.1f}" stroke="#e6e9ee"/>' + text(72, Y(gy) + 4, str(gy), 11.5, "end", MUT)
    for gx in range(0, xmax + 1, 10):
        b += text(X(gx), H - 34, str(gx), 11.5, "middle", MUT)
    b += f'<line x1="{X(1):.1f}" y1="{Y(137):.1f}" x2="{X(xmax):.1f}" y2="{Y(68*xmax+69):.1f}" stroke="#c2702d" stroke-width="2" stroke-dasharray="7 5"/>'
    for n, c, _ in pts:
        b += f'<circle cx="{X(n):.1f}" cy="{Y(c):.1f}" r="4.5" fill="#2f5d9e"/>'
    b += text((W + 80) / 2, H - 12, "blocks N = ⌊(L + 8) / 64⌋ + 1", 12.5, "middle")
    b += text(90, 64, f"{len(pts)} regression files, 0 B to 4095 B (no input gaps); dashed line = 68N + 69", 12, color=MUT)
    open(f"{OUT}/latency.svg", "w").write(svg(W, H, b, "Latency versus number of blocks", "Plotted from sim/latency_no_bubbles.log (measured in simulation)"))


if __name__ == "__main__":
    block_diagram()
    core_fsm()
    padding()
    latency()
    print(sorted(os.listdir(OUT)))
