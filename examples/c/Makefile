# Build the C examples. Needs libnl:
#   Debian/Ubuntu: apt install libnl-genl-3-dev
#   Fedora:        dnf install libnl3-devel
#   Arch:          pacman -S libnl
CC     ?= gcc
CFLAGS ?= -Wall -Wextra -O2
NL_CFLAGS := $(shell pkg-config --cflags libnl-genl-3.0 2>/dev/null)
NL_LIBS   := $(shell pkg-config --libs   libnl-genl-3.0 2>/dev/null)

PROGS := nl80211-dump

.PHONY: all clean
all: $(PROGS)

nl80211-dump: nl80211-dump.c
	$(CC) $(CFLAGS) $(NL_CFLAGS) -o $@ $< $(NL_LIBS)

clean:
	rm -f $(PROGS)
