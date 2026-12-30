#!/bin/sh
# make-pki.sh DIR - throw-away PKI for lab L18, valid for two days.
#
#   ca        the CA that the station trusts
#   server    EAP server, name radius.lab.example
#   client    station
#   other     signed by the same CA, for another name (a web server)
#   rogue     name radius.lab.example, signed by a CA the station does not know
# SPDX-License-Identifier: BSD-3-Clause
set -eu
umask 077
mkdir -p "$1"; cd "$1"

ca() {      # NAME SUBJECT
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 \
        -keyout "$1.key" -out "$1.pem" -subj "$2" \
        -addext "basicConstraints=critical,CA:TRUE" \
        -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
}
leaf() {    # NAME CA SUBJECT USAGE SAN
    openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
        -keyout "$1.key" -out "$1.csr" -subj "$3" 2>/dev/null
    printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=%s\nsubjectAltName=%s\n' \
        "$4" "$5" > "$1.ext"
    openssl x509 -req -in "$1.csr" -CA "$2.pem" -CAkey "$2.key" -CAcreateserial \
        -days 2 -extfile "$1.ext" -out "$1.pem" 2>/dev/null
}
ca ca "/O=Lab L18/CN=Lab L18 CA"
ca rogue-ca "/O=Lab L18/CN=Lab L18 CA"          # same name, another key
leaf server ca "/O=Lab L18/CN=radius.lab.example" serverAuth DNS:radius.lab.example
leaf client ca "/O=Lab L18/CN=device-0001" clientAuth email:device-0001@lab.example
leaf other ca "/O=Lab L18/CN=www.lab.example" serverAuth DNS:www.lab.example
leaf rogue rogue-ca "/O=Lab L18/CN=radius.lab.example" serverAuth DNS:radius.lab.example
for c in server client other rogue; do
    printf '%-7s ' "$c"
    openssl x509 -in "$c.pem" -noout -subject -ext subjectAltName | tr -s '\n ' ' '
    openssl verify -CAfile ca.pem "$c.pem" >/dev/null 2>&1 && echo "[trusted CA]" || echo "[NOT trusted]"
done
