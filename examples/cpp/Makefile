# Build the C++23 examples. Needs libpcap:
#   Debian/Ubuntu: apt install libpcap-dev
#   Fedora:        dnf install libpcap-devel
# A C++23 compiler with <print> (GCC 14+ / Clang 18+).
CXX      ?= g++
CXXFLAGS ?= -std=c++23 -O2 -Wall -Wextra

PROGS := wifi-survey

.PHONY: all clean
all: $(PROGS)

wifi-survey: wifi-survey.cpp
	$(CXX) $(CXXFLAGS) -o $@ $< -lpcap

clean:
	rm -f $(PROGS)
