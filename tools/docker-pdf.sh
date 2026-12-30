#!/bin/sh
# docker-pdf.sh - run md2pdf.py in the wifi-course/pdf image, without network.
#
#   tools/docker-pdf.sh --format slides --track kernel
#
# Sources go in and PDFs come out as tar streams: bind mounts fail on some
# hosts (autofs, sshfs). The diagram cache survives in build/cache.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
cd "$(dirname "$0")/.."
image=${PDF_IMAGE:-wifi-course/pdf}
mkdir -p build/cache
tar cf - presentation labs appendices diagrams illustrations tools build/cache docs/wifi-stack-linux.md \
  | docker run --rm -i --network none -e "SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-}" "$image" sh -c '
      [ -n "$SOURCE_DATE_EPOCH" ] || unset SOURCE_DATE_EPOCH
      tar xf - && python3 tools/md2pdf.py "$@" >&2; s=$?
      tar cf - build; exit $s' md2pdf "$@" \
  | tar xf -
