#!/usr/bin/env python3
"""mkillust.py - generate the Wi-Fi radio and PHY illustrations as SVG files.

Drawn to scale from the numbers of IEEE 802.11, which Graphviz cannot do:

  ill-bands.svg          the 2.4, 5 and 6 GHz bands and their channel counts
  ill-channels24.svg     2.4 GHz channels 1..14 and the non-overlapping 1/6/11
  ill-widths.svg         20/40/80/160/320 MHz channel bonding (5 and 6 GHz)
  ill-ofdma.svg          Wi-Fi 6 OFDMA: resource units sharing one channel
  ill-mimo.svg           SU-MIMO vs MU-MIMO spatial streams
  ill-ppdu.svg           PPDU preamble formats: legacy, HT, VHT, HE, EHT

Usage: mkillust.py OUTPUT_DIR
Only the Python standard library is used.
"""
import os
import sys

FONT = "DejaVu Sans, Liberation Sans, Arial, sans-serif"
BLUE, DARK, GREEN, ORANGE, RED, GRAY, PURPLE = (
    "#4a6fa5", "#2c4a75", "#4a8a4a", "#b5852b", "#a54a4a", "#8a96a8", "#7a5aa5")


def svg(w, h, body, title):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
            f'font-family="{FONT}"><title>{title}</title>\n' + "\n".join(body) + "\n</svg>\n")


def text(x, y, s, size=10, anchor="start", color="#1d1d1f", weight="normal", italic=False):
    st = ' font-style="italic"' if italic else ""
    return (f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" text-anchor="{anchor}" fill="{color}" '
            f'font-weight="{weight}"{st}>{s}</text>')


def rect(x, y, w, h, fill, stroke=None, op=1.0, rx=2):
    s = f' stroke="{stroke}" stroke-width="1.2"' if stroke else ""
    return f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{rx}" fill="{fill}" fill-opacity="{op}"{s}/>'


def bands():
    w, h = 980, 300
    b = [text(w / 2, 24, "Wi-Fi bands: 2.4 GHz, 5 GHz and 6 GHz (channel counts for 20 MHz)", 13, "middle", DARK, "bold")]
    rows = [
        ("2.4 GHz ISM", "2400-2483.5 MHz", "~3 usable (1, 6, 11)", "b/g/n/ax (Wi-Fi 4/6)", RED, 0.14),
        ("5 GHz U-NII", "5150-5895 MHz", "~25 (DFS on many)", "a/n/ac/ax/be (Wi-Fi 5/6/7)", BLUE, 0.14),
        ("6 GHz U-NII-5..8", "5925-7125 MHz", "59 (AFC/LPI)", "ax (6E)/be (Wi-Fi 6E/7)", GREEN, 0.14),
    ]
    y = 56
    for name, rng, chans, std, col, op in rows:
        b.append(rect(60, y, 860, 56, col, col, op))
        b.append(text(74, y + 22, name, 12, "start", col, "bold"))
        b.append(text(74, y + 40, rng, 10, "start", DARK))
        b.append(text(460, y + 22, "channels: " + chans, 10.5, "start", DARK))
        b.append(text(460, y + 40, "standards: " + std, 10, "start", GRAY))
        y += 72
    b.append(text(w / 2, y + 2, "6 GHz nearly doubles the spectrum; it requires WPA3/OWE and power control (LPI/AFC).",
                  10, "middle", GRAY, italic=True))
    return svg(w, h, b, "Wi-Fi bands")


def channels24():
    w, h = 980, 300
    x0, x1 = 60, 920
    f0, f1 = 2401.0, 2484.0
    fx = lambda f: x0 + (f - f0) / (f1 - f0) * (x1 - x0)
    b = [text(w / 2, 24, "2.4 GHz channels 1-14 (22 MHz wide, 5 MHz apart): only 1, 6, 11 do not overlap",
              12.5, "middle", DARK, "bold")]
    axis_y = 250
    for ch in range(1, 14):
        fc = 2407 + 5 * ch
        col = GREEN if ch in (1, 6, 11) else GRAY
        op = 0.22 if ch in (1, 6, 11) else 0.10
        xa, xb, xc = fx(fc - 11), fx(fc + 11), fx(fc)
        top = 70 if ch in (1, 6, 11) else 120
        b.append(f'<path d="M{xa:.1f},{axis_y} Q{xa+6:.1f},{top+6} {xc:.1f},{top} Q{xb-6:.1f},{top+6} {xb:.1f},{axis_y} z" '
                 f'fill="{col}" fill-opacity="{op}" stroke="{col}" stroke-width="{1.5 if ch in (1,6,11) else 1}"/>')
        b.append(text(xc, top - 4, str(ch), 10, "middle", col, "bold" if ch in (1, 6, 11) else "normal"))
    b.append(f'<line x1="{x0}" y1="{axis_y}" x2="{x1}" y2="{axis_y}" stroke="{DARK}" stroke-width="1.3"/>')
    for ch in (1, 6, 11):
        fc = 2407 + 5 * ch
        b.append(text(fx(fc), axis_y + 16, f"{fc} MHz", 9, "middle", GREEN, "bold"))
    return svg(w, h, b, "2.4 GHz channels")


def widths():
    w, h = 980, 280
    b = [text(w / 2, 24, "Channel bonding: 20/40/80/160/320 MHz (5 GHz up to 160; 6 GHz/Wi-Fi 7 adds 320)",
              12.5, "middle", DARK, "bold")]
    widths_mhz = [(20, BLUE), (40, GREEN), (80, ORANGE), (160, PURPLE), (320, RED)]
    x0 = 60
    full = 860
    y = 60
    for mhz, col in widths_mhz:
        bar = full * mhz / 320
        b.append(rect(x0, y, bar, 30, col, col, 0.18))
        b.append(text(x0 + 8, y + 20, f"{mhz} MHz", 11, "start", col, "bold"))
        note = {20: "Wi-Fi 1-7 (mandatory)", 40: "Wi-Fi 4+", 80: "Wi-Fi 5+",
                160: "Wi-Fi 5/6 (optional)", 320: "Wi-Fi 7 (6 GHz)"}[mhz]
        b.append(text(x0 + bar + 10, y + 20, note, 10, "start", GRAY))
        y += 42
    b.append(text(w / 2, y + 6, "Wider channels raise peak rate but need clean spectrum; 6 GHz has the room, 2.4 GHz does not.",
                  10, "middle", GRAY, italic=True))
    return svg(w, h, b, "Channel widths")


def ofdma():
    w, h = 980, 260
    b = [text(w / 2, 24, "Wi-Fi 6 OFDMA: one 20 MHz channel split into Resource Units for several stations at once",
              12, "middle", DARK, "bold")]
    x0, bar = 60, 860
    # single-user OFDM (Wi-Fi 5)
    b.append(text(x0, 58, "Wi-Fi 5 (OFDM): whole channel, one user per transmission", 10.5, "start", DARK))
    b.append(rect(x0, 66, bar, 26, BLUE, BLUE, 0.18))
    b.append(text(x0 + bar / 2, 83, "STA A (entire 20 MHz)", 10, "middle", BLUE, "bold"))
    # OFDMA (Wi-Fi 6)
    b.append(text(x0, 128, "Wi-Fi 6 (OFDMA): channel divided into RUs, multiple users in parallel", 10.5, "start", DARK))
    cols = [(GREEN, "A\n106-tone", 0.42), (ORANGE, "B\n52", 0.22), (PURPLE, "C\n52", 0.22), (RED, "D\n26", 0.14)]
    x = x0
    for col, lbl, frac in cols:
        seg = bar * frac
        b.append(rect(x, 136, seg - 3, 26, col, col, 0.2))
        b.append(text(x + seg / 2, 153, lbl.replace("\n", " "), 9.5, "middle", col, "bold"))
        x += seg
    b.append(text(w / 2, 200, "OFDMA cuts latency and overhead for many small frames (IoT, dense networks).",
                  10, "middle", GRAY, italic=True))
    return svg(w, h, b, "OFDMA")


def mimo():
    w, h = 980, 280
    b = [text(w / 2, 24, "MIMO: multiple spatial streams. SU-MIMO serves one client; MU-MIMO serves several",
              12, "middle", DARK, "bold")]

    def ap(cx, cy):
        return [f'<rect x="{cx-26:.1f}" y="{cy-16:.1f}" width="52" height="32" rx="5" fill="{DARK}" fill-opacity="0.12" stroke="{DARK}"/>',
                text(cx, cy + 4, "AP", 11, "middle", DARK, "bold")]

    def sta(cx, cy, lbl, col):
        return [f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="15" fill="{col}" fill-opacity="0.15" stroke="{col}"/>',
                text(cx, cy + 4, lbl, 10, "middle", col, "bold")]

    # SU-MIMO
    b += ap(140, 150)
    b += sta(360, 150, "C1", BLUE)
    for dy, col in ((-10, BLUE), (0, BLUE), (10, BLUE)):
        b.append(f'<line x1="166" y1="{150+dy}" x2="344" y2="{150+dy}" stroke="{col}" stroke-width="1.4" marker-end="url(#a)"/>')
    b.append(text(250, 110, "SU-MIMO: 3 streams -> 1 client", 10.5, "middle", BLUE, "bold"))
    # MU-MIMO
    b += ap(600, 150)
    b += sta(850, 95, "C1", GREEN)
    b += sta(850, 150, "C2", ORANGE)
    b += sta(850, 205, "C3", PURPLE)
    for ty, col in ((95, GREEN), (150, ORANGE), (205, PURPLE)):
        b.append(f'<line x1="626" y1="150" x2="834" y2="{ty}" stroke="{col}" stroke-width="1.4" marker-end="url(#a)"/>')
    b.append(text(720, 60, "MU-MIMO: streams -> several clients at once", 10.5, "middle", DARK, "bold"))
    b.insert(1, f'<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="{DARK}"/></marker></defs>')
    return svg(w, h, b, "MIMO")


def ppdu():
    w, h = 980, 320
    b = [text(w / 2, 24, "PPDU preamble evolution: each generation prepends new training fields (back-compatible)",
              12, "middle", DARK, "bold")]
    rows = [
        ("Legacy (a/g)", [("L-STF", GRAY), ("L-LTF", GRAY), ("L-SIG", GRAY), ("DATA", BLUE)]),
        ("HT (Wi-Fi 4)", [("L-STF", GRAY), ("L-LTF", GRAY), ("L-SIG", GRAY), ("HT-SIG", GREEN), ("HT-STF/LTF", GREEN), ("DATA", BLUE)]),
        ("VHT (Wi-Fi 5)", [("L-STF", GRAY), ("L-LTF", GRAY), ("L-SIG", GRAY), ("VHT-SIG-A", ORANGE), ("VHT-STF/LTF", ORANGE), ("VHT-SIG-B", ORANGE), ("DATA", BLUE)]),
        ("HE (Wi-Fi 6)", [("L-STF", GRAY), ("L-LTF", GRAY), ("L-SIG", GRAY), ("RL-SIG", PURPLE), ("HE-SIG-A", PURPLE), ("HE-STF/LTF", PURPLE), ("DATA", BLUE)]),
        ("EHT (Wi-Fi 7)", [("L-STF", GRAY), ("L-LTF", GRAY), ("L-SIG", GRAY), ("RL-SIG", RED), ("U-SIG", RED), ("EHT-SIG", RED), ("EHT-STF/LTF", RED), ("DATA", BLUE)]),
    ]
    y = 56
    for name, fields in rows:
        b.append(text(60, y + 17, name, 10.5, "start", DARK, "bold"))
        x = 200
        for lbl, col in fields:
            seg = 95 if lbl == "DATA" else 78
            b.append(rect(x, y, seg, 26, col, col, 0.2))
            b.append(text(x + seg / 2, y + 17, lbl, 8.5, "middle", col, "bold"))
            x += seg + 3
        y += 42
    b.append(text(w / 2, y + 6, "Older stations decode L-SIG and defer; newer fields (U-SIG, EHT-SIG) carry MU/OFDMA/320 MHz info.",
                  9.5, "middle", GRAY, italic=True))
    return svg(w, h, b, "PPDU formats")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    outdir = sys.argv[1]
    os.makedirs(outdir, exist_ok=True)
    for name, fn in (("ill-bands", bands), ("ill-channels24", channels24), ("ill-widths", widths),
                     ("ill-ofdma", ofdma), ("ill-mimo", mimo), ("ill-ppdu", ppdu)):
        with open(os.path.join(outdir, name + ".svg"), "w", encoding="utf-8") as f:
            f.write(fn())


if __name__ == "__main__":
    main()
