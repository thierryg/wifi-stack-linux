#!/usr/bin/env python3
"""check_plan.py - check that the course matches the plan in README.md.

Compares the course map, the lab table, the diagram inventory, and
labs/versions.lock with the files that exist. Prints every difference.

    tools/check_plan.py            check, exit status 1 on any difference
    tools/check_plan.py --counts   print the slide count of every module

SPDX-License-Identifier: BSD-3-Clause
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import md2pdf  # noqa: E402

ROOT = md2pdf.ROOT
# kind of each diagram, as announced in the plan's outline: "D01 title (kind)"
GROUPS = {
    "Class and object": ("class", "object"),
    "Sequence": ("sequence",),
    "State": ("state",),
    "Activity and decision": ("activity",),
    "Component": ("component",),
    "Deployment": ("deployment",),
    "Data flow and tree": ("data flow", "tree"),
}


def table(readme: str, first_header: str) -> list[list[str]]:
    """Rows of the first Markdown table whose header starts with first_header."""
    lines = readme.splitlines()
    for i, line in enumerate(lines):
        if line.startswith(f"| {first_header} |"):
            rows = []
            for row in lines[i + 2:]:
                if not row.startswith("|"):
                    break
                rows.append([c.strip().strip("*") for c in row.strip().strip("|").split("|")])
            return rows
    raise SystemExit(f"README.md: no table starting with '| {first_header} |'")


def check(root: Path = ROOT) -> list[str]:
    errors = []
    readme = (root / "README.md").read_text(encoding="utf-8")
    docs = {d.number: d for d in md2pdf.load_course(root) if d.kind == "module"}

    # Course map
    rows = [r for r in table(readme, "#") if r[0].isdigit()]
    total = next(r for r in table(readme, "#") if r[1] == "Total")
    for number, title, part, _day, minutes, slides, labs in rows:
        d = docs.get(int(number))
        if not d:
            errors.append(f"module {number}: no source file")
            continue
        for key, want in (("title", title), ("part", part), ("minutes", minutes), ("labs", labs),
                          ("slides", slides)):
            if d.meta.get(key) != want:
                errors.append(f"module {number}: {key} is '{d.meta.get(key)}', README says '{want}'")
    for name, col in (("minutes", 4), ("slides", 5)):
        if sum(int(r[col]) for r in rows) != int(total[col]):
            errors.append(f"course map: total {name} should be {sum(int(r[col]) for r in rows)}")

    # Diagrams and illustrations: planned, present, and used by the right module
    outline = readme[readme.index("Detailed outline\n"):]
    kinds = {}
    for m in re.finditer(r"^#### Module (\d+)\..*?(?=^#{3,4} |^## )", outline, re.M | re.S):
        body = docs[int(m[1])].body if int(m[1]) in docs else ""
        for fig, desc in re.findall(r"\b([DI]\d\d) ([^;\n]+)", m[0]):
            kind = re.search(r"\(([^()]+)\)\s*$", desc)
            if fig[0] == "D":
                kinds[fig] = kind[1] if kind else ""
            folder = "diagrams" if fig[0] == "D" else "illustrations"
            files = list((root / folder).glob(f"{fig}-*"))
            if len(files) != 1:
                errors.append(f"{fig}: {len(files)} files in {folder}/")
            elif f"{folder}/{files[0].name}" not in body:
                errors.append(f"{fig}: not used in module {m[1]}")
            else:
                head = files[0].read_text(encoding="utf-8")[:1200]
                if "Checked against" not in head and fig[0] == "D":
                    errors.append(f"{fig}: no 'Checked against' comment")
    inventory = {r[0]: r[1] for r in table(readme, "Kind")}
    for group, names in GROUPS.items():
        n = sum(k in names for k in kinds.values())
        if str(n) != inventory.get(group):
            errors.append(f"inventory: {group} is {n}, README says {inventory.get(group)}")
    if inventory.get("Total diagrams") != str(len(kinds)):
        errors.append(f"inventory: total diagrams is {len(kinds)}")

    # Labs
    for lab, module, _title, *_ in (r for r in table(readme, "Lab") if re.fullmatch(r"L\d\d", r[0])):
        dirs = list((root / "labs").glob(f"{lab}-*"))
        if len(dirs) != 1:
            errors.append(f"{lab}: {len(dirs)} folders")
            continue
        for part in ("README.md", "start", "solution", "check.sh", "trainer.md"):
            if not (dirs[0] / part).exists():
                errors.append(f"{lab}: no {part}")
        if int(module) in docs and lab not in docs[int(module)].meta.get("labs", ""):
            errors.append(f"{lab}: not listed by module {module}")

    # Appendices A to N, and pinned versions
    have = {p.name[0] for p in (root / "appendices").glob("[A-Z]-*.md")}
    errors += [f"appendix {a}: missing" for a in "ABCDEFGHIJKLMN" if a not in have]
    lock = dict(re.findall(r"^([A-Z0-9_]+)=(\S+)$", (root / "labs/versions.lock").read_text(), re.M))
    args = dict(re.findall(r"^ARG ([A-Z0-9_]+)=(\S+)$", (root / "labs/common/Dockerfile").read_text(), re.M))
    errors += [f"versions.lock: {k}={v}, Dockerfile has {args[k]}"
               for k, v in lock.items() if k in args and args[k] != v]
    return errors


def main() -> int:
    if sys.argv[1:] == ["--counts"]:
        for d in md2pdf.load_course(ROOT):
            print(f"{d.number:2} {len(md2pdf.slide_titles(d.body)):3} {d.title}")
        return 0
    errors = check()
    print("\n".join(errors) or "check_plan: the course matches the plan")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
