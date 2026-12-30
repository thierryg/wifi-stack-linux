#!/bin/sh
# Did the 4-way handshake fail on the credential?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
grep -h 'WRONG_KEY\|4-Way Handshake failed' "$STALOG" | sed -n 1,3p
grep -h 'invalid MIC\|POSSIBLE-PSK' "$APLOG" | sed -n 1,3p
grep -q 'invalid MIC\|POSSIBLE-PSK' "$APLOG" || exit 1
echo "message 2 of the 4-way handshake has a bad MIC on the AP: the PMKs differ"
