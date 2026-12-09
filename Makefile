# Makefile - build the document and the examples.
#
#   make              docs/wifi-stack-linux.pdf
#   make examples     build every example whose toolchain is installed
#   make lint         shellcheck, python byte-compile, node --check
#   make clean        remove build outputs
#
# Variables: CC, CXX (C++23 compiler, e.g. CXX=g++-14), CARGO, GO, NODE, PYTHON.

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

.PHONY: all pdf examples examples-c examples-cpp examples-rust examples-go lint clean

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
	$(PYTHON) -m py_compile examples/python/*.py docs/mkseq.py docs/mkillust.py
	@if command -v $(NODE) >/dev/null 2>&1; then for f in examples/nodejs/*.mjs; do $(NODE) --check $$f || exit 1; done; fi

clean:
	rm -rf docs/build examples/go/bin examples/rust/target examples/nodejs/node_modules
	find examples docs -name __pycache__ -type d -prune -exec rm -rf {} +
	$(MAKE) -C examples/c clean
	$(MAKE) -C examples/cpp clean
