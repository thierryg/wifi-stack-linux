"""drop-reasons.py - print "number name" for every mac80211 drop reason.

Run by run.sh through drgn, with the types of the running mac80211 module.
SPDX-License-Identifier: BSD-3-Clause
"""
for name, value in prog.type("enum ___mac80211_drop_reason").enumerators:
    print(value, name.removeprefix("___"))
