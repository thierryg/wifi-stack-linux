#!/bin/sh
# build.sh - build the driver of this lab, inside the lab image or the lab VM.
#
#   build.sh [solution|start] [KDIR...]     default: solution, course kernel
#   build.sh solution all                   course kernel, 6.1 and 7.4 trees
#
# The sources are copied to $BUILD_DIR/N (default /tmp/toy-build), one folder per
# kernel, so the repository stays clean. Exit status: 0 if all trees build
# without a warning. The module for the first tree is $BUILD_DIR/1/*.ko.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
lab=$(cd "$(dirname "$0")" && pwd -P)
variant=${1:-solution}; [ $# -eq 0 ] || shift
course=/lib/modules/$(cat /opt/kernel/release 2>/dev/null || uname -r)/build
case ${1:-} in
    "") set -- "$course" ;;
    all) set -- "$course" /opt/compat/oldest /opt/compat/newest ;;
esac
base=${BUILD_DIR:-/tmp/toy-build}
# Messages about the build environment, not about the code: pahole and BTF, and,
# for trees that were only prepared, the absence of symbol versions.
environment='differs from the one used|Module.symvers is missing|undefined!|unresolved symbol'
status=0 n=0
for kdir in "$@"; do
    n=$((n + 1)); out=$base/$n; log=$base/$n.log
    rm -rf "$out"; mkdir -p "$out"
    cp "$lab/$variant"/* "$out/"
    # The compat trees were never built: they have no symbol versions, so
    # modpost can only warn about unresolved symbols there.
    extra=""
    case $kdir in /opt/compat/*) extra="KBUILD_MODPOST_WARN=1" ;; esac
    # shellcheck disable=SC2086
    if make -C "$kdir" M="$out" W=1 ${SPARSE:+C=1} $extra modules >"$log" 2>&1; then
        warnings=$(grep -iE 'warning:' "$log" | grep -cvE "$environment" || true)
    else
        warnings=failed
    fi
    release=$(cat "$kdir/include/config/kernel.release")
    if [ "$warnings" = 0 ]; then
        echo "BUILD OK    $variant  $release"
    else
        echo "BUILD FAIL  $variant  $release ($warnings)"; status=1
        grep -iE -A4 'warning:|error:|\*\*\* ' "$log" | grep -vE "$environment" | head -40 >&2
    fi
done
exit $status
