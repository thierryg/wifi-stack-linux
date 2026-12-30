#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""sync_readme.py - rewrite README.md numeric cells to match the files on disk.

The plan's prose (titles, parts, lab descriptions, outline) is authoritative for
wording; the module front matter is authoritative for counts. This rewrites the
course-map rows (title, part, minutes, slides, labs) and its totals from the
actual module front matter, keeping the Day column. Run after writing modules,
then run tools/check_plan.py to confirm. Usage: sync_readme.py [README.md]
"""
from __future__ import annotations
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import md2pdf  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "README.md"
    text = path.read_text(encoding="utf-8")
    docs = {d.number: d for d in md2pdf.load_course(ROOT) if d.kind == "module"}

    lines = text.splitlines()
    # locate the course-map table by its header
    try:
        h = next(i for i, ln in enumerate(lines) if ln.startswith("| # | Module |"))
    except StopIteration:
        raise SystemExit("README: course-map header '| # | Module |' not found")

    out = lines[:h + 2]  # header + separator
    i = h + 2
    tot_min = tot_slides = 0
    row_re = re.compile(r"^\|\s*(\d+)\s*\|.*\|\s*(\d+)\s*\|\s*([0-9]+)\s*\|"
                        r"\s*([0-9]+)\s*\|.*\|$")
    total_line = None
    body = []
    while i < len(lines) and lines[i].startswith("|"):
        ln = lines[i]
        m = row_re.match(ln)
        if m and int(m.group(1)) in docs:
            n = int(m.group(1))
            d = docs[n]
            day = ln.split("|")[4].strip()  # keep the Day column
            minutes = str(d.meta.get("minutes", "")).strip()
            slides = str(d.meta.get("slides", "")).strip()
            labs = str(d.meta.get("labs", "")).strip() or "-"
            title = d.title
            part = str(d.meta.get("part", "")).strip()
            body.append(f"| {n} | {title} | {part} | {day} | {minutes} | "
                        f"{slides} | {labs} |")
            tot_min += int(minutes)
            tot_slides += int(slides)
        elif "Total" in ln:
            total_line = ln
        i += 1

    out += body
    # rebuild the totals row, keeping its leading empty cells / shape
    out.append(f"|  | Total |  |  | {tot_min} | {tot_slides} | "
               f"{len(docs)} modules |"
               if total_line is None else
               re.sub(r"\|\s*[0-9]+\s*\|\s*[0-9]+\s*\|[^|]*\|$",
                      f"| {tot_min} | {tot_slides} | {len(docs)} modules |",
                      total_line))
    out += lines[i:]

    path.write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"synced {path}: {len(body)} modules, {tot_min} min, "
          f"{tot_slides} slides")
    return 0


if __name__ == "__main__":
    sys.exit(main())
