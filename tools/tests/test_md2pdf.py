"""Unit tests of the converter. Standard library only; no external program runs.

    python3 -m unittest discover -s tools/tests
"""
import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import md2pdf as m  # noqa: E402

MODULE = """---
module: {n}
title: Title {n}
part: I
minutes: 10
slides: {slides}
labs: {labs}
kernel: 7.3
---

## First

Text.

::: notes
Note.
:::

{extra}
"""


class Course(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "presentation").mkdir()

    def module(self, n, extra="", slides=1, labs="-"):
        p = self.root / f"presentation/{n:02}-x.md"
        p.write_text(MODULE.format(n=n, extra=extra, slides=slides, labs=labs))
        return p


class Arguments(unittest.TestCase):
    def test_ranges(self):
        self.assertEqual(m.parse_ranges("5-7,1,6"), [1, 5, 6, 7])

    def test_bad_ranges(self):
        for bad in ("", "a", "0", "28", "9-5", "1,,2"):
            with self.subTest(bad), self.assertRaises(ValueError):
                m.parse_ranges(bad)

    def test_every_track_is_valid(self):
        for spec in m.TRACKS.values():
            m.parse_ranges(spec)

    def test_rejected_combinations(self):
        for argv in (["--modules", "1", "--track", "kernel"], ["--modules", "99"], ["--jobs", "0"],
                     ["--track", "talk", "--format", "handbook"], ["--format", "docx"]):
            with self.subTest(argv), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as e:
                    m.arguments(argv)
                self.assertEqual(e.exception.code, 2)


class Sources(Course):
    def test_numeric_order(self):
        for n in (10, 2, 1):
            self.module(n)
        self.assertEqual([d.number for d in m.load_course(self.root)], [1, 2, 10])

    def test_missing_module(self):
        self.module(1)
        with self.assertRaises(m.SourceError):
            m.load_course(self.root, [1, 2])

    def test_valid_module(self):
        self.module(1)
        self.assertEqual(m.validate(m.load_course(self.root), self.root), [])

    def errors(self, *args, **kwargs):
        self.module(1, *args, **kwargs)
        return "\n".join(m.validate(m.load_course(self.root), self.root))

    def test_slide_count(self):
        self.assertIn("1 slides, front matter says 3", self.errors(slides=3))

    def test_heading_in_code_is_not_a_slide(self):
        self.assertEqual(self.errors("```sh\n## not a slide\n```"), "")

    def test_broken_link_and_image(self):
        out = self.errors("[a](nope.md) ![b](../diagrams/D99.mmd)")
        self.assertIn("nope.md", out)
        self.assertIn("D99.mmd", out)

    def test_link_in_code_is_ignored(self):
        self.assertEqual(self.errors("`[a](nope.md)`"), "")

    def test_unclosed_div(self):
        self.assertIn("fenced divs", self.errors("::: security\ntext"))

    def test_reference_outside_repository(self):
        self.assertIn("leaves the repository", self.errors("[a](../../../../etc/passwd)"))


class Slides(unittest.TestCase):
    HTML = ('<section id="a" class="level2"><h2>A</h2><div class="notes"><div class="pitfall">x</div>y</div></section>'
            '<section id="b" class="level2 talk"><h2>B</h2>z</section>')

    def test_split(self):
        self.assertEqual(len(m.split_slides(self.HTML)), 2)

    def test_nested_notes_are_removed(self):
        self.assertEqual(m.drop_notes(m.split_slides(self.HTML)[0]),
                         '<section id="a" class="level2"><h2>A</h2></section>')

    def test_fit_class(self):
        self.assertIn('class="fit-2 level2"', m.with_fit(m.split_slides(self.HTML)[0], 2))


class Diagrams(Course):
    def test_cache_name_follows_content(self):
        p = self.root / "D01-x.mmd"
        p.write_text("a")
        first = m.cache_name(p)
        self.assertEqual(first, m.cache_name(p))
        self.assertNotEqual(first, m.cache_name(p, b"theme"))
        p.write_text("b")
        self.assertNotEqual(first, m.cache_name(p))

    def test_cache_hit_runs_nothing(self):
        src, cache = self.root / "D01-x.dot", self.root / "cache"
        src.write_text("digraph{}")
        cache.mkdir()
        (cache / (m.cache_name(src) + ".svg")).write_text("<svg/>")
        with mock.patch.object(m, "run") as run:
            m.render_diagram(src, cache)
        run.assert_not_called()

    def test_missing_tool(self):
        src = self.root / "D01-x.dot"
        src.write_text("digraph{}")
        with mock.patch.object(m.shutil, "which", return_value=None), self.assertRaises(m.ToolError):
            m.render_diagram(src, self.root / "cache")

    def test_svg_is_used_as_is(self):
        src = self.root / "I01-x.svg"
        self.assertEqual(m.render_diagram(src, self.root), src)


class Links(Course):
    def test_links_between_sources(self):
        self.module(1, "[next](02-x.md) [out](https://kernel.org) `[code](02-x.md)`")
        self.module(2)
        docs = m.load_course(self.root)
        out = m.rewrite(docs[0], docs, {})
        self.assertIn("[next](#m02)", out)
        self.assertIn("(https://kernel.org)", out)

    def test_link_to_unselected_module_becomes_text(self):
        self.module(1, "see [next](02-x.md).")
        self.module(2)
        docs = m.load_course(self.root, [1])
        self.assertIn("see next.", m.rewrite(docs[0], docs, {}))


class Network(unittest.TestCase):
    def test_refused(self):
        for url in ("https://example.org/a.png", "http://localhost/", "ftp://x/y"):
            with self.subTest(url), self.assertRaises(ValueError):
                m.local_only(url)


if __name__ == "__main__":
    unittest.main()
