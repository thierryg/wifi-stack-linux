#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
# fw-ghidra-load.sh - import a carved firmware section into Ghidra headless at
# its real base address, run auto-analysis, and export functions and symbols.
#
# Scope: owned hardware, interoperability/security research; no redistribution.
#
# Usage: fw-ghidra-load.sh <section.bin> <base-addr> [options]
#   -o DIR        output/project directory (default: ./ghidra-out)
#   -l LANG       Ghidra language id (e.g. ARM:LE:32:Cortex, see below)
#   -s SCRIPT     extra post-analysis Ghidra script to run
# Needs Ghidra: set GHIDRA_HOME, or have analyzeHeadless on PATH.
#
# Pick the language from fw-archid.py:
#   Cortex-M  -> ARM:LE:32:Cortex
#   ARM LE    -> ARM:LE:32:v7      ARM BE -> ARM:BE:32:v7
#   MIPS LE   -> MIPS:LE:32:default
#   Xtensa    -> install the community Xtensa SLEIGH, then Xtensa:LE:32:default
#   ARC       -> install the community ARC SLEIGH processor module first
set -eu

sec=${1:?usage: fw-ghidra-load.sh <section.bin> <base-addr> [-o dir] [-l lang] [-s script]}
base=${2:?missing base address, e.g. 0x00900000}
shift 2

out=./ghidra-out
lang=ARM:LE:32:Cortex
post=
while [ $# -gt 0 ]; do
	case $1 in
		-o) out=$2; shift 2 ;;
		-l) lang=$2; shift 2 ;;
		-s) post=$2; shift 2 ;;
		*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
[ -f "$sec" ] || { echo "not a file: $sec" >&2; exit 1; }

headless=
if [ -n "${GHIDRA_HOME:-}" ] && [ -x "$GHIDRA_HOME/support/analyzeHeadless" ]; then
	headless="$GHIDRA_HOME/support/analyzeHeadless"
elif command -v analyzeHeadless >/dev/null 2>&1; then
	headless=$(command -v analyzeHeadless)
else
	cat >&2 <<EOF
Ghidra not found. Install it and set GHIDRA_HOME, or put analyzeHeadless on PATH.
  export GHIDRA_HOME=/opt/ghidra
Then re-run. For ARC/Xtensa cores, drop the community SLEIGH processor module
into \$GHIDRA_HOME/Ghidra/Processors/ before loading.
EOF
	exit 3
fi

mkdir -p "$out"
proj=fw_$(basename "$sec" .bin)
# Emit a tiny post-script that exports the function list if none was given.
if [ -z "$post" ]; then
	post="$out/ExportFns.java"
	cat > "$post" <<'JAVA'
// Ghidra post-analysis script: list functions to <program>.functions.txt
import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.Function;
public class ExportFns extends GhidraScript {
    public void run() throws Exception {
        java.io.PrintWriter w = new java.io.PrintWriter(
            getProgramFile().getParentFile() + "/functions.txt");
        for (Function f : currentProgram.getFunctionManager().getFunctions(true))
            w.println(f.getEntryPoint() + "  " + f.getName());
        w.close();
        println("wrote functions.txt");
    }
}
JAVA
fi
postdir=$(dirname "$post")
postname=$(basename "$post")

echo "importing $sec at $base as $lang into $out/$proj ..."
"$headless" "$out" "$proj" \
	-import "$sec" \
	-processor "$lang" \
	-loader BinaryLoader -loader-baseAddr "$base" \
	-scriptPath "$postdir" -postScript "$postname" \
	-analysisTimeoutPerFile 900 \
	-overwrite

echo
echo "done. Open the project in the Ghidra GUI to continue:"
echo "  - find the command dispatch: the handler that indexes a function-"
echo "    pointer array by the host command opcode"
echo "  - name handlers from the driver's fw/api/* command enums"
echo "  - then emulate one handler with fw-emulate.py"
