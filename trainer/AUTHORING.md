# Authoring guide

Rules for every file under `presentation/`, `labs/`, `appendices/`, `diagrams/`, and `illustrations/`.
`presentation/08-transmit-path.md` is the reference module: copy its shape.

## A module file

`presentation/NN-short-name.md`, starting with this front matter (flat `key: value` lines):

    ---
    module: 8
    title: Transmit path
    part: II
    minutes: 105
    slides: 22
    labs: L08
    kernel: 7.3
    ---

- `slides` must equal the number of level-2 headings (code excluded). Aim for the plan's count, plus or minus two. `labs` is `-` when there is no lab, else `L15, L16`.
- One `## Heading` is one slide. The heading states the idea ("Encryption runs late because keys change"), not a topic ("Encryption").
- Order: 1 "Key question and objectives" slide, content slides that follow the plan's numbering, a "Source walk" slide,
  "Common mistakes" (its notes introduce the lab when there is one), then "Summary and review questions".
- Slide body: at most ~70 words, or one table of at most 7 rows, or one code excerpt under 25 lines, or one diagram plus one line.
- Every slide has speaker notes: 60 to 200 words that teach, not a repeat of the bullets. They are the body text of the handbook.

      ::: notes
      Text. Paragraphs, lists, and code are allowed.
      :::

- Add `{.talk}` after the heading of the 5 or 6 slides that belong to the 60-minute talk (modules 1, 5, 8, 12, 20 only).
- Callouts use fenced divs, whose label is added by the theme: `::: older`, `::: security`, `::: embedded`, `::: pitfall`.
- Two columns: `:::: columns`, then two `::: column` blocks.
- Review questions: at least five. Their answers go in the notes of that slide.

## Facts

- Check every structure, function, field, constant, and file name against the source of the kernel in the front matter. Never write one from memory.
- Every code excerpt starts with a comment giving its file and version: `/* net/mac80211/tx.c, Linux 7.3, abridged */`.
- A version-dependent claim names its release and where to check it (file, commit, document, or standard clause).
- Label interfaces: *stable UAPI*, *in-kernel API*, or *debug only*.
- IEEE and Wi-Fi Alliance text is paraphrased, never copied.
- If a fact cannot be checked, leave it out, or say in the notes that it is unverified.
- Output shown for a command is real output from the lab image, shortened only at a line `[...]`.

## Language

US technical English, active voice, short sentences. Define an acronym once per module. No filler and no marketing tone.

## Diagrams and illustrations

- Reference: `![D18. The transmit path](../diagrams/D18-transmit-path.mmd)`, alone on its line. The alt text becomes the caption.
- Mermaid (`.mmd`) by default, Graphviz (`.dot`) when layout needs control, hand-written `.svg` for illustrations.
- Start each file with comments: ID and title, `Checked against: Linux 7.3`, and the source files (`%%` in Mermaid, `//` in Graphviz, `<!-- -->` in SVG).
- At most 12 nodes, or 7 lifelines and about 16 messages. Slides are 16:9: prefer wide diagrams to tall ones.
- Boundary crossings carry the real command, callback, or frame name.
- Colors by layer, always with a text label too:

  | Layer | Fill | Stroke |
  |---|---|---|
  | User space | `#e6f4e6` | `#4a8a4a` |
  | Kernel | `#eef3fb` | `#4a6fa5` |
  | Driver | `#fff4e0` | `#b5852b` |
  | Firmware | `#fdf0e6` | `#b5652b` |
  | Air or peer | `#f1eafa` | `#7a5aa5` |

- SVG illustrations: `viewBox` about 1200x560, font `DejaVu Sans`, text at least 16 units, no external resources, CSS filters, `foreignObject`, or `textPath`.

## Labs

`labs/LNN-short-name/` holds `README.md` (`# LNN. Title` first, then: goal, duration, needs, steps, expected result, cleanup, going further),
`start/`, `solution/`, `check.sh`, and `trainer.md` (timing, usual failures, answers).

- `labs/common/lab-run.sh LNN` runs `solution/run.sh` and then `check.sh` in one VM. Inside, the current directory is `/work`, `LAB` is the lab's
  folder, and `OUT` is a writable result directory. `check.sh` reads `$OUT`, prints one `PASS:` or `FAIL:` line per criterion, and exits nonzero on any failure.
- `check.sh` tests a result the learner produced, never its own expectations.
- Shell scripts are POSIX `sh`, pass ShellCheck, and source `labs/common/env.sh`.
- Hardware labs (L10, L12, L21, L22) ship recorded or synthetic data labeled as such, and a `check.sh` that runs without hardware.
- Disruptive frames only on `mac80211_hwsim`.
- Text in an SVG is not wrapped or clipped for you. Count about 11 units per character at size 18, and look at the result.

## Look at the result

    tools/docker-pdf.sh --modules 8 --jobs 3 --output build/m08.pdf      # slides
    pdftoppm -r 45 -png build/m08.pdf /tmp/m08 && montage /tmp/m08-*.png -tile 5x -geometry +6+6 /tmp/m08.png

The build fails when a slide does not fit its page, even with the smallest text: shorten or split the slide.
