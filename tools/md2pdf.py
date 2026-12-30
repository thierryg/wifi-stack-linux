#!/usr/bin/env python3
"""md2pdf.py - build the course PDFs from the Markdown sources.

    tools/md2pdf.py --format slides                 every module, 16:9
    tools/md2pdf.py --format handbook --paper letter
    tools/md2pdf.py --track kernel                  a predefined track
    tools/md2pdf.py --modules 1,5-9 --output x.pdf
    tools/md2pdf.py --check                         validate, build nothing

Pipeline: front matter check -> Mermaid/Graphviz rendering (cached by content
hash) -> Pandoc -> theme -> WeasyPrint -> overflow check.

External programs: pandoc, dot, mmdc (mermaid-cli). They are run with argument
lists, never through a shell, and nothing is fetched from the network. Use
`make course-pdf-docker` to get them all from tools/Dockerfile.

Exit status: 0 success, 1 invalid sources, 2 usage error, 3 missing tool.
SPDX-License-Identifier: BSD-3-Clause
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import datetime as dt
import hashlib
import html
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parent.parent
TITLE = "The Linux Wi-Fi Stack"
SUBTITLE = "Internals, Drivers, Security, and Embedded Integration"
TRACKS = {
    "kernel": "1,3-9,12,16,17,21",
    "security": "1,3,4,6,18-20,24",
    "embedded": "1,4,13,14,16,18,21-23",
    "talk": "1,5,8,12,20",  # only the slides tagged {.talk}
    "firmware-re": "1,3,16,25,26,27",
}
PARTS = [
    (1, 4, "I", "Foundations"),
    (5, 9, "II", "Core kernel internals"),
    (10, 15, "III", "Advanced MAC features"),
    (16, 17, "IV", "Drivers and firmware"),
    (18, 20, "V", "User space and security"),
    (21, 24, "VI", "Engineering and production"),
    (25, 27, "VII", "Firmware and reverse engineering"),
]
REQUIRED = ("module", "title", "part", "minutes", "slides", "labs", "kernel")
PANDOC_FROM = "markdown-yaml_metadata_block-implicit_figures+pipe_tables+fenced_divs+task_lists"
IMG_RE = re.compile(r"!\[([^\]]*)\]\(([^)\s]+)\)(\{[^}]*\})?")
LINK_RE = re.compile(r"(?<!!)\[[^\]]*\]\(([^)\s]+)\)")
FENCE_RE = re.compile(r"^(`{3,}|~{3,}).*?^\1[`~]*[ \t]*$", re.M | re.S)
FIT_CLASSES = ("", "fit-1", "fit-2", "fit-3")


class SourceError(Exception):
    """A problem in the course sources (exit status 1)."""


class ToolError(Exception):
    """A missing or failing external program (exit status 3)."""


@dataclass
class Doc:
    """One Markdown source: a module, a lab, or an appendix."""
    path: Path
    kind: str                       # module | intro | lab | appendix
    anchor: str
    meta: dict = field(default_factory=dict)
    body: str = ""

    @property
    def title(self) -> str:
        return self.meta.get("title", self.path.stem)

    @property
    def number(self) -> int:
        return int(self.meta.get("module", 0))


# --- Sources -------------------------------------------------------------------
def parse_ranges(text: str, low: int = 1, high: int = 27) -> list[int]:
    """'1,5-9' -> [1, 5, 6, 7, 8, 9]. Sorted, without duplicates."""
    out: set[int] = set()
    for item in text.split(","):
        m = re.fullmatch(r"\s*(\d+)(?:\s*-\s*(\d+))?\s*", item)
        if not m:
            raise ValueError(f"bad module range: {item!r}")
        a, b = int(m[1]), int(m[2] or m[1])
        if a > b or a < low or b > high:
            raise ValueError(f"module range out of bounds: {item!r} (allowed {low}-{high})")
        out.update(range(a, b + 1))
    return sorted(out)


def split_front_matter(text: str) -> tuple[dict, str]:
    """Read a flat `key: value` front matter block; no YAML library needed."""
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        return {}, text
    meta = {}
    for line in m[1].splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, sep, value = line.partition(":")
        if not sep:
            raise ValueError(f"bad front matter line: {line!r}")
        meta[key.strip()] = value.strip().strip('"')
    return meta, text[m.end():]


def strip_code(text: str) -> str:
    """Blank out fenced code so its '##' and links are not parsed as Markdown."""
    text = FENCE_RE.sub(lambda m: "\n" * m[0].count("\n"), text)
    return re.sub(r"`[^`\n]+`", "", text)


def slide_titles(body: str) -> list[str]:
    return [m[1].strip() for m in re.finditer(r"^## (.+)$", strip_code(body), re.M)]


def load(path: Path, kind: str) -> Doc:
    try:
        meta, body = split_front_matter(path.read_text(encoding="utf-8"))
    except ValueError as e:
        raise SourceError(f"{path}: {e}") from e
    m = re.match(r"([A-Z]?\d+|[A-Z])", path.parent.name if kind == "lab" else path.stem)
    key = (m[1] if m else path.stem).lower()
    if kind != "module" and "title" not in meta:
        h = re.search(r"^# (.+)$", body, re.M)
        if h:
            meta["title"] = h[1].strip()
            body = body[:h.start()] + body[h.end():]
    return Doc(path, kind, {"module": "m", "intro": "m", "lab": "", "appendix": "app-"}[kind] + key,
               meta, body)


def load_course(root: Path, modules: list[int] | None = None, extras: bool = False) -> list[Doc]:
    """Modules in numeric order; with extras, also the intro, labs, appendices."""
    docs = []
    for p in sorted((root / "presentation").glob("[0-9][0-9]-*.md")):
        n = int(p.name[:2])
        if n == 0 or modules is None or n in modules:
            docs.append(load(p, "intro" if n == 0 else "module"))
    if modules is not None:
        missing = set(modules) - {d.number for d in docs if d.kind == "module"}
        if missing:
            raise SourceError(f"no source for module(s) {sorted(missing)}")
    if extras:
        wanted = {x for d in docs for x in re.findall(r"L\d\d", d.meta.get("labs", ""))}
        docs += [load(p, "lab") for p in sorted((root / "labs").glob("L[0-9][0-9]-*/README.md"))
                 if p.parent.name[:3] in wanted]
        docs += [load(p, "appendix") for p in sorted((root / "appendices").glob("[A-Z]-*.md"))]
    return docs


def validate(docs: list[Doc], root: Path) -> list[str]:
    """Return every problem found: front matter, slide counts, images, links."""
    errors = []
    for d in docs:
        rel = d.path.relative_to(root)
        if d.kind == "module":
            missing = [k for k in REQUIRED if not d.meta.get(k)]
            if missing:
                errors.append(f"{rel}: front matter lacks {', '.join(missing)}")
                continue
            if int(d.path.name[:2]) != d.number:
                errors.append(f"{rel}: front matter says module {d.number}")
            n = len(slide_titles(d.body))
            if n != int(d.meta["slides"]):
                errors.append(f"{rel}: {n} slides, front matter says {d.meta['slides']}")
        text = strip_code(d.body)
        opened = len(re.findall(r"^:::+ *[\w{]", text, re.M))
        closed = len(re.findall(r"^:::+ *$", text, re.M))
        if opened != closed:
            errors.append(f"{rel}: {opened} fenced divs opened, {closed} closed")
        if len(re.findall(r"^(?:```|~~~)", d.body, re.M)) % 2:
            errors.append(f"{rel}: unbalanced code fence")
        refs = [m[2] for m in IMG_RE.finditer(text)] + LINK_RE.findall(text)
        for ref in refs:
            if re.match(r"(https?|mailto):|#", ref):
                continue
            target = (d.path.parent / unquote(ref.split("#")[0])).resolve()
            if not target.exists():
                errors.append(f"{rel}: broken link or image: {ref}")
            elif not target.is_relative_to(root.resolve()):
                errors.append(f"{rel}: reference leaves the repository: {ref}")
    return errors


# --- Diagrams --------------------------------------------------------------------
def need(tool: str, hint: str) -> str:
    path = shutil.which(tool)
    if not path:
        raise ToolError(f"'{tool}' not found: {hint}, or use `make course-pdf-docker`")
    return path


def run(cmd: list[str], what: str, stdin: str | None = None) -> str:
    r = subprocess.run(cmd, input=stdin, capture_output=True, text=True, check=False)
    if r.returncode:
        raise ToolError(f"{what} failed ({cmd[0]}):\n{(r.stderr or r.stdout).strip()[-1500:]}")
    return r.stdout


def cache_name(src: Path, config: bytes = b"") -> str:
    digest = hashlib.sha256(src.read_bytes() + b"\0" + config).hexdigest()[:16]
    return f"{src.stem}-{digest}"


def render_diagram(src: Path, cache: Path, use_cache: bool = True) -> Path:
    """Render .mmd to PNG or .dot to SVG; other images are used as they are."""
    if src.suffix not in (".mmd", ".dot"):
        return src
    theme = ROOT / "tools/themes/mermaid.json"
    mermaid = src.suffix == ".mmd"
    out = cache / (cache_name(src, theme.read_bytes() if mermaid else b"") + (".png" if mermaid else ".svg"))
    if use_cache and out.exists():
        return out
    cache.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name("tmp-" + out.name)
    if mermaid:
        # PNG on purpose: WeasyPrint ignores the foreignObject labels of Mermaid SVG
        cmd = [need("mmdc", "install @mermaid-js/mermaid-cli"), "-q", "-i", str(src), "-o", str(tmp),
               "-c", str(theme), "-s", "3", "-b", "white", "-w", "1400"]
        if os.environ.get("MERMAID_PUPPETEER_CONFIG"):
            cmd += ["-p", os.environ["MERMAID_PUPPETEER_CONFIG"]]
    else:
        cmd = [need("dot", "install graphviz"), "-Tsvg", str(src), "-o", str(tmp)]
    run(cmd, f"rendering {src.name}")
    if not tmp.exists() or not tmp.stat().st_size:
        raise ToolError(f"rendering {src.name} produced no image")
    tmp.replace(out)
    return out


def render_all(docs: list[Doc], cache: Path, use_cache: bool, jobs: int) -> dict[Path, Path]:
    sources = {(d.path.parent / unquote(m[2])).resolve()
               for d in docs for m in IMG_RE.finditer(strip_code(d.body))
               if not re.match(r"https?:", m[2])}
    with cf.ThreadPoolExecutor(max_workers=jobs) as pool:
        return dict(zip(sorted(sources), pool.map(
            lambda s: render_diagram(s, cache, use_cache), sorted(sources))))


# --- HTML --------------------------------------------------------------------------
def doc_anchor(target: Path, docs: list[Doc]) -> str | None:
    for d in docs:
        if d.path.resolve() == target or (d.kind == "lab" and d.path.parent.resolve() == target):
            return d.anchor
    return None


def rewrite(doc: Doc, docs: list[Doc], images: dict[Path, Path]) -> str:
    """Point images at rendered files, and links between sources at PDF anchors."""
    def img(m):
        src = (doc.path.parent / unquote(m[2])).resolve()
        kind = "illustration" if src.suffix == ".svg" else "diagram"
        return (f'\n\n<figure class="{kind}"><img src="{images[src].as_uri()}" alt="{html.escape(m[1])}"/>'
                f"<figcaption>{html.escape(m[1])}</figcaption></figure>\n\n")

    def link(m):
        label, ref = m[1], m[2]
        if re.match(r"(https?|mailto):", ref):
            return m[0]
        if ref.startswith("#"):
            return f"[{label}](#{doc.anchor}-{ref[1:]})"
        anchor = doc_anchor((doc.path.parent / unquote(ref.split("#")[0])).resolve(), docs)
        return f"[{label}](#{anchor})" if anchor else label

    def outside_code(text):
        text = IMG_RE.sub(img, text)
        return re.sub(r"(?<!!)\[([^\]]*)\]\(([^)\s]+)\)", link, text)

    out, pos = [], 0
    for m in FENCE_RE.finditer(doc.body):
        out += [outside_code(doc.body[pos:m.start()]), m[0]]
        pos = m.end()
    out.append(outside_code(doc.body[pos:]))
    return "".join(out)


def to_html(doc: Doc, docs: list[Doc], images: dict[Path, Path]) -> str:
    return run([need("pandoc", "install pandoc"), "--from", PANDOC_FROM, "--to", "html5",
                "--section-divs", "--wrap=none", f"--id-prefix={doc.anchor}-"],
               f"converting {doc.path.name}", rewrite(doc, docs, images))


def split_slides(fragment: str) -> list[str]:
    """Split pandoc's --section-divs output on its top-level level2 sections."""
    starts = [m.start() for m in re.finditer(r'<section id="[^"]*" class="[^"]*\blevel2\b', fragment)]
    ends = starts[1:] + [len(fragment)]
    return [fragment[a:b] for a, b in zip(starts, ends)]


def drop_notes(slide: str) -> str:
    """Remove <div class="notes"> blocks, balanced; slides carry no notes."""
    out, pos = [], 0
    while (m := re.compile(r'<div class="notes">').search(slide, pos)):
        out.append(slide[pos:m.start()])
        depth, pos = 1, m.end()
        for t in re.compile(r"<div\b|</div>").finditer(slide, pos):
            depth += 1 if t[0] != "</div>" else -1
            if depth == 0:
                pos = t.end()
                break
        else:
            raise SourceError("unbalanced notes block")
    return "".join(out) + slide[pos:]


def part_of(n: int) -> tuple[str, str]:
    for a, b, roman, name in PARTS:
        if a <= n <= b:
            return roman, name
    return "", ""


def with_fit(slide: str, level: int) -> str:
    if not level:
        return slide
    return re.sub(r'class="', f'class="{FIT_CLASSES[level]} ', slide, count=1)


def slides_body(doc: Doc, fragment: str, fits: list[int], talk: bool) -> str:
    slides = [drop_notes(s) for s in split_slides(fragment)]
    if talk:
        slides = [s for s in slides if re.match(r'<section id="[^"]*" class="[^"]*\btalk\b', s)]
    slides = [with_fit(s, f) for s, f in zip(slides, fits or [0] * len(slides))]
    if doc.kind == "module":
        roman, name = part_of(doc.number)
        labs = doc.meta["labs"]
        lab = "" if labs == "-" else f" &middot; Lab {html.escape(labs)}"
        cover = (f'<section class="cover" id="{doc.anchor}"><p class="part">Part {roman} &middot; {name}</p>'
                 f'<h1>{doc.number}. {html.escape(doc.title)}</h1>'
                 f'<p class="facts">{doc.meta["minutes"]} minutes{lab} &middot; Linux {doc.meta["kernel"]}</p></section>')
    else:
        cover = f'<section class="cover" id="{doc.anchor}"><h1>{html.escape(doc.title)}</h1></section>'
    return f'<div class="module" data-title="{html.escape(doc.title)}">{cover}{"".join(slides)}</div>'


def handbook_body(doc: Doc, fragment: str) -> str:
    label = {"module": f"{doc.number}. ", "appendix": "", "lab": "", "intro": ""}[doc.kind]
    return (f'<article class="{doc.kind}"><h1 id="{doc.anchor}">{html.escape(label + doc.title)}</h1>'
            f"{fragment}</article>")


def toc(docs: list[Doc]) -> str:
    rows, last = [], None
    for d in docs:
        group = {"module": "Part {} - {}".format(*part_of(d.number)), "lab": "Labs",
                 "appendix": "Appendices", "intro": ""}[d.kind]
        if group and group != last:
            rows.append(f'<li class="group">{html.escape(group)}</li>')
            last = group
        num = f"{d.number}. " if d.kind == "module" else ""
        rows.append(f'<li><a href="#{d.anchor}">{num}{html.escape(d.title)}</a></li>')
    return f'<nav id="toc"><h1>Contents</h1><ul>{"".join(rows)}</ul></nav>'


def page(body: str, fmt: str, paper: str, subtitle: str) -> str:
    epoch = os.environ.get("SOURCE_DATE_EPOCH")
    when = dt.datetime.fromtimestamp(int(epoch), dt.timezone.utc) if epoch else dt.datetime.now(dt.timezone.utc)
    themes = ROOT / "tools/themes"
    css = "".join((themes / f).read_text(encoding="utf-8") for f in ("common.css", f"{fmt}.css"))
    size = "" if fmt == "slides" else f"@page {{ size: {'A4' if paper == 'a4' else 'Letter'} }}"
    title = (f'<section class="title-page"><h1>{TITLE}</h1><p class="subtitle">{SUBTITLE}</p>'
             f'<p class="edition">{html.escape(subtitle)}</p><p class="date">{when:%B %Y}</p></section>')
    return (f'<!DOCTYPE html><html lang="en-US"><head><meta charset="utf-8"><title>{TITLE}: {SUBTITLE}</title>'
            f'<meta name="description" content="Advanced training for embedded Linux, security and DevSecOps engineers">'
            f'<meta name="keywords" content="Linux, Wi-Fi, 802.11, cfg80211, mac80211, nl80211">'
            f'<meta name="dcterms.created" content="{when:%Y-%m-%dT%H:%M:%SZ}">'
            f'<meta name="dcterms.modified" content="{when:%Y-%m-%dT%H:%M:%SZ}">'
            f"<style>{css}{size}</style></head><body>{title}{body}</body></html>")


# --- PDF ----------------------------------------------------------------------------
def local_only(url: str, *args, **kwargs):
    """WeasyPrint URL fetcher that refuses the network."""
    if urlparse(url).scheme not in ("file", "data"):
        raise ValueError(f"network access refused: {url}")
    from weasyprint import default_url_fetcher
    return default_url_fetcher(url, *args, **kwargs)


def weasy(document: str):
    try:
        from weasyprint import HTML
    except ImportError as e:
        raise ToolError("Python module 'weasyprint' not found: pip install -r tools/requirements.txt, "
                        "or use `make course-pdf-docker`") from e
    return HTML(string=document, base_url=str(ROOT), url_fetcher=local_only)


def overflowing(document: str, ids: list[str]) -> list[int]:
    """Indexes of the slides that need more than one page."""
    pages = weasy(document).render().pages
    at = {a: i for i, p in enumerate(pages) for a in p.anchors}
    starts = [at[i] for i in ids]
    ends = starts[1:] + [len(pages)]
    return [k for k, (a, b) in enumerate(zip(starts, ends)) if b - a > 1]


def fit_module(args: tuple[Doc, str, bool, Path]) -> tuple[list[int], list[str]]:
    """Choose the smallest text reduction that keeps each slide on one page."""
    doc, fragment, talk, cache = args
    slides = split_slides(slides_body(doc, fragment, [], talk))
    if not slides:
        return [], []
    ids = [re.match(r'<section id="([^"]*)"', s)[1] for s in slides]
    probe = page(slides_body(doc, fragment, [], talk), "slides", "a4", "")
    key = cache / f"fit-{hashlib.sha256(re.sub('dcterms[^>]*', '', probe).encode()).hexdigest()[:20]}.json"
    if key.exists():
        fits, bad = json.loads(key.read_text())
        return fits, bad
    fits = [0] * len(ids)
    bad: list[int] = []
    for level in range(len(FIT_CLASSES)):
        bad = overflowing(page(slides_body(doc, fragment, fits, talk), "slides", "a4", ""), ids)
        if not bad or level == len(FIT_CLASSES) - 1:
            break
        for k in bad:
            fits[k] = level + 1
    titles = [html.unescape(re.sub(r"<[^>]+>", "", re.search(r"<h2.*?</h2>", slides[k], re.S)[0])) for k in bad]
    cache.mkdir(parents=True, exist_ok=True)
    key.write_text(json.dumps([fits, titles]))
    return fits, titles


def build(docs: list[Doc], a: argparse.Namespace) -> Path:
    cache = ROOT / "build/cache"
    images = render_all(docs, cache, not a.no_cache, a.jobs)
    with cf.ThreadPoolExecutor(max_workers=a.jobs) as pool:
        fragments = list(pool.map(lambda d: to_html(d, docs, images), docs))
    talk = a.track == "talk"
    problems = []
    if a.format == "slides":
        with cf.ProcessPoolExecutor(max_workers=a.jobs) as pool:
            fitted = list(pool.map(fit_module, [(d, f, talk, cache) for d, f in zip(docs, fragments)]))
        for d, (fits, bad) in zip(docs, fitted):
            problems += [f"{d.path.name}: slide overflows its page: {t}" for t in bad]
        body = "".join(slides_body(d, f, fit, talk) for d, f, (fit, _) in zip(docs, fragments, fitted))
    else:
        body = "".join(handbook_body(d, f) for d, f in zip(docs, fragments))
    if problems:
        raise SourceError("\n".join(problems))
    edition = {"kernel": "Kernel and driver track", "security": "Security and DevSecOps track",
               "embedded": "Embedded integration track", "talk": "Conference talk"}.get(
                   a.track, "Slides" if a.format == "slides" else "Handbook")
    out = Path(a.output) if a.output else ROOT / "build" / (
        f"wifi-course-{a.track + '-' if a.track else ''}{a.format}"
        f"{'-' + a.paper if a.format == 'handbook' else ''}.pdf")
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(out.name + ".tmp")
    weasy(page(toc(docs) + body, a.format, a.paper, edition)).write_pdf(tmp)
    if tmp.read_bytes()[:5] != b"%PDF-":
        raise ToolError("WeasyPrint did not produce a PDF")
    tmp.replace(out)
    return out


def arguments(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Convert the course's Markdown sources to PDF.")
    p.add_argument("--format", choices=("slides", "handbook"), default="slides")
    group = p.add_mutually_exclusive_group()
    group.add_argument("--modules", metavar="LIST", help="for example 1,5-9")
    group.add_argument("--track", choices=sorted(TRACKS))
    p.add_argument("--paper", choices=("a4", "letter"), default="a4", help="handbook page size")
    p.add_argument("--output", metavar="FILE", help="default: a name under build/")
    p.add_argument("--check", action="store_true", help="validate the sources, build nothing")
    p.add_argument("--no-cache", action="store_true", help="render every diagram again")
    p.add_argument("--jobs", type=int, default=min(6, os.cpu_count() or 1))
    a = p.parse_args(argv)
    try:
        spec = TRACKS[a.track] if a.track else a.modules
        a.selected = parse_ranges(spec) if spec else None
    except ValueError as e:
        p.error(str(e))
    if a.jobs < 1:
        p.error("--jobs must be at least 1")
    if a.track == "talk" and a.format != "slides":
        p.error("the talk track exists as slides only")
    return a


def main(argv: list[str] | None = None) -> int:
    a = arguments(argv)
    try:
        docs = load_course(ROOT, a.selected, extras=a.format == "handbook" or a.check)
        if a.track == "talk":
            docs = [d for d in docs if d.kind == "module"]
        if not docs:
            raise SourceError("no course sources found")
        errors = validate(docs, ROOT)
        if errors:
            raise SourceError("\n".join(errors))
        if a.check:
            print(f"md2pdf: {len(docs)} documents valid")
            return 0
        out = build(docs, a)
        print(f"md2pdf: {out} ({out.stat().st_size / 1e6:.1f} MB)")
        return 0
    except SourceError as e:
        print(f"md2pdf: invalid sources:\n{e}", file=sys.stderr)
        return 1
    except ToolError as e:
        print(f"md2pdf: {e}", file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())
