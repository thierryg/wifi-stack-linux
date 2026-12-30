# Makefile - build the document and the examples.
#
#   make              docs/wifi-stack-linux.pdf
#   make examples     build every example whose toolchain is installed
#   make lint         shellcheck, python byte-compile, node --check
#   make lab-image    the lab Docker image: Linux $(KERNEL_VERSION) + Wi-Fi tools
#   make lab          run examples/tools/*.sh in the lab VM -> results/*.txt
#   make lab EX="10-iw 30-hostapd"   only these (examples/tools/NAME.sh)
#   make shell        interactive shell in the lab image (then: lab/vm.sh bash)
#   make clean        remove build outputs
#
# Course (presentation/, labs/, appendices/):
#   make course              one deliverable, dist/wifi-course-complete.pdf (Docker)
#   make course-check        sources, plan consistency, converter unit tests
#   make course-pdf-image    PDF tool image (tools/Dockerfile)
#   make course-image        lab image: debug kernel, hostap 2.12 (labs/common/Dockerfile)
#   make course-labs         run every VM lab and its check (LABS="L04 L08" for some)
#   make course-clean-docker remove the two course images
#
# Variables: CC, CXX (C++23 compiler, e.g. CXX=g++-14), CARGO, GO, NODE, PYTHON,
# DOCKER, IMAGE, KERNEL_VERSION, EX.

DOC_MD  := docs/wifi-stack-linux.md
DOC_PDF := docs/wifi-stack-linux.pdf
DOC_DEPS := docs/style.css docs/build-pdf.sh docs/mkseq.py docs/mkillust.py \
            $(wildcard docs/diagrams/*.dot docs/diagrams/*.seq) \
            $(shell find examples -type f \( -name '*.c' -o -name '*.cpp' -o -name '*.hpp' -o -name '*.rs' \
                 -o -name '*.go' -o -name '*.mjs' -o -name '*.py' -o -name '*.sh' -o -name Makefile -o -name Cargo.toml \))

CXX    ?= g++
CARGO  ?= cargo
GO     ?= go
NODE   ?= node
PYTHON ?= python3
DOCKER ?= docker
KERNEL_VERSION ?= 7.3.8
IMAGE ?= lab/wifi:7.3
EX ?=
# /dev/kvm makes the VM fast; without it QEMU emulates the CPU (slow but works)
KVM := $(shell test -w /dev/kvm && echo --device /dev/kvm)

# --- Course -------------------------------------------------------------------
PDF_IMAGE ?= wifi-course/pdf
LAB_IMAGE ?= wifi-course/lab:7.3
LABS ?= $(sort $(patsubst labs/%,%,$(wildcard labs/L[0-9][0-9]-*)))

.PHONY: course course-combined course-check course-pdf-image course-image course-labs course-clean-docker
.PHONY: all pdf examples examples-c examples-cpp examples-rust examples-go lint clean \
        lab-image lab shell

all: pdf

pdf: $(DOC_PDF)

$(DOC_PDF): $(DOC_MD) $(DOC_DEPS)
	docs/build-pdf.sh $(DOC_MD) $@

examples: examples-c examples-cpp examples-rust examples-go

examples-c:
	$(MAKE) -C examples/c

examples-cpp:
	$(MAKE) -C examples/cpp CXX="$(CXX)"

examples-rust:
	@if command -v $(CARGO) >/dev/null 2>&1; then cd examples/rust && $(CARGO) build --release; \
	 else echo "skip Rust: cargo not found (needs Rust >= 1.85)"; fi

examples-go:
	@if command -v $(GO) >/dev/null 2>&1; then cd examples/go && $(GO) vet ./... && $(GO) build -o bin/ ./...; \
	 else echo "skip Go: go not found (needs Go >= 1.22)"; fi

lint:
	shellcheck examples/shell/*.sh docs/build-pdf.sh
	shellcheck -s sh lab/vm.sh lab/run-all.sh lab/config-check.sh
	# the tool scripts source lab/wifi-env.sh at run time; -e silences the
	# resulting "not following / unused var" false positives, not real bugs
	shellcheck -s sh -e SC1091,SC2034,SC2016 lab/wifi-env.sh examples/tools/*.sh
	# lab example scripts (sandbox-only; sysfs/netdev names are controlled, so
	# the ls/quote info diagnostics SC2012/SC2086 are silenced alongside the
	# source/unused-var ones)
	shellcheck -s sh -e SC1091,SC2034,SC2016,SC2012,SC2086 \
	  examples/stack/*.sh examples/drivers/*.sh examples/frames/*.sh \
	  examples/capture/*.sh examples/crypto/*.sh examples/auth/*.sh \
	  examples/config/*.sh examples/modes/*.sh examples/security/*.sh
	$(PYTHON) -m py_compile examples/python/*.py docs/mkseq.py docs/mkillust.py
	find examples -name '*.py' -print0 | xargs -0 $(PYTHON) -m py_compile
	@if command -v $(NODE) >/dev/null 2>&1; then for f in examples/nodejs/*.mjs; do $(NODE) --check $$f || exit 1; done; fi

lab-image:
	$(DOCKER) build --build-arg KERNEL_VERSION=$(KERNEL_VERSION) -t $(IMAGE) lab

# Bind mounts do not work on every host (a path component that is a symlink or
# an autofs mount makes Docker fail), so lab/ and examples/ are streamed into
# the container with tar and results/ is streamed back the same way.
lab:
	tar cf - --exclude=target --exclude=node_modules --exclude=bin lab examples \
	  | $(DOCKER) run --rm -i --name wifi-tools-$$$$ $(KVM) $(IMAGE) \
	      sh -c 'tar xf - && sh lab/run-all.sh $(EX) >&2; s=$$?; tar cf - results; exit $$s' \
	  | tar xf -

shell:
	tar cf - --exclude=target --exclude=node_modules --exclude=bin lab examples \
	  | $(DOCKER) run --rm -i --name wifi-shell-$$$$ $(KVM) $(IMAGE) sh -c 'tar xf - && sleep infinity' & \
	  sleep 2; $(DOCKER) exec -it wifi-shell-$$$$ bash; $(DOCKER) rm -f wifi-shell-$$$$ >/dev/null

clean:
	rm -rf build docs/build examples/go/bin examples/rust/target examples/nodejs/node_modules
	find examples docs tools labs -name __pycache__ -type d -prune -exec rm -rf {} +
	$(MAKE) -C examples/c clean
	$(MAKE) -C examples/cpp clean

# Build the course and leave exactly one deliverable in dist/. The slides deck
# and the one-hour talk are still rendered (into build/) for anyone who wants
# them, but the single hand-out is assembled by course-combined.
course: course-check
	mkdir -p dist
	PDF_IMAGE=$(PDF_IMAGE) tools/docker-pdf.sh --format slides --output build/wifi-course-slides.pdf
	PDF_IMAGE=$(PDF_IMAGE) tools/docker-pdf.sh --format handbook --output build/wifi-course-handbook-a4.pdf
	PDF_IMAGE=$(PDF_IMAGE) tools/docker-pdf.sh --track talk --output build/wifi-course-talk.pdf
	$(MAKE) course-combined

# One deliverable: the full course handbook (every slide with its speaker notes,
# all 29 labs, and the appendices) followed by the reference handbook, merged
# into a single PDF. $(DOC_PDF) is used as-is (it is committed); it is not a
# prerequisite here, so the merge never triggers a host-side rebuild of it.
course-combined: build/wifi-course-handbook-a4.pdf
	mkdir -p dist
	pdfunite build/wifi-course-handbook-a4.pdf $(DOC_PDF) dist/wifi-course-complete.pdf
	@echo "  single deliverable: dist/wifi-course-complete.pdf"

course-check:
	$(PYTHON) tools/md2pdf.py --check
	$(PYTHON) tools/check_plan.py
	$(PYTHON) -m unittest discover -s tools/tests

course-pdf-image:
	$(DOCKER) build -t $(PDF_IMAGE) - < tools/Dockerfile

# The context is streamed, for the same reason as in the lab target above.
course-image:
	tar cf - lab/wifi.fragment lab/config-check.sh labs/common \
	  | $(DOCKER) build -f labs/common/Dockerfile -t $(LAB_IMAGE) -

course-labs:
	@s=0; for l in $(LABS); do \
	  LAB_IMAGE=$(LAB_IMAGE) labs/common/lab-run.sh $$(echo $$l | cut -c1-3) || s=1; done; exit $$s

course-clean-docker:
	-$(DOCKER) image rm $(PDF_IMAGE) $(LAB_IMAGE)
