#!/bin/sh
# Check the results of L18. Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
# no_link NAME: the station never completed a connection in that attempt
no_link() { [ -s "$OUT/$1.log" ] && ! grep -q CTRL-EVENT-CONNECTED "$OUT/$1.log" &&
    ! grep -q wpa_state=COMPLETED "$OUT/$1-status.txt"; }
criterion "SAE: connected, AKM is SAE, management frame protection on" sh -c '
    f=$OUT/sae-sta-status.txt; grep -qx wpa_state=COMPLETED "$f" &&
    grep -qx key_mgmt=SAE "$f" && grep -qx pmf=2 "$f"'
criterion "SAE: hash-to-element was used" grep -qx sae_h2e=1 "$OUT/sae-sta-status.txt"
criterion "SAE: data passes" grep -q " 0% packet loss" "$OUT/sae-sta-ping.txt"
criterion "EAP-TLS: connected with method TLS, port authorized" sh -c '
    f=$OUT/eap-sta-status.txt; grep -qx wpa_state=COMPLETED "$f" &&
    grep -q "^selectedMethod=13 " "$f" && grep -qx "suppPortStatus=Authorized" "$f"'
criterion "EAP-TLS: data passes" grep -q " 0% packet loss" "$OUT/eap-sta-ping.txt"
criterion "the station checks both the CA and the server name" sh -c '
    grep -q "^ *ca_cert=" "$OUT/eap-sta.conf" &&
    grep -Eq "^ *(domain_match|domain_suffix_match)=" "$OUT/eap-sta.conf"'
criterion "certificate from an unknown CA rejected (reason 1)" \
    grep -q "CTRL-EVENT-EAP-TLS-CERT-ERROR reason=1 " "$OUT/rogue-ca.log"
criterion "no connection to that server" no_link rogue-ca
criterion "certificate for another name rejected (reason 10)" \
    grep -q "CTRL-EVENT-EAP-TLS-CERT-ERROR reason=10 " "$OUT/rogue-name.log"
criterion "no connection to that server either" no_link rogue-name
verdict
