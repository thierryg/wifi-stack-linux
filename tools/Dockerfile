# PDF build image for the course: every external program md2pdf.py calls.
#
#   docker build -t wifi-course/pdf tools
#   make course-pdf-docker
#
# SPDX-License-Identifier: BSD-3-Clause
FROM debian:trixie-slim

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        python3 weasyprint pandoc graphviz \
        fonts-dejavu fonts-liberation2 \
        nodejs npm chromium ca-certificates \
        poppler-utils make \
    && rm -rf /var/lib/apt/lists/*

# mermaid-cli drives the distribution's Chromium: no browser is downloaded.
ARG MERMAID_CLI_VERSION=11
ENV PUPPETEER_SKIP_DOWNLOAD=1 PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium
RUN npm install -g --no-fund --no-audit @mermaid-js/mermaid-cli@${MERMAID_CLI_VERSION} \
    && npm cache clean --force

# Chromium cannot create its own sandbox in an unprivileged container; the
# container is the sandbox, and the build runs with --network none.
RUN printf '{"args":["--no-sandbox","--disable-gpu"]}\n' > /etc/puppeteer.json
ENV MERMAID_PUPPETEER_CONFIG=/etc/puppeteer.json HOME=/tmp XDG_CACHE_HOME=/tmp/cache
WORKDIR /work
