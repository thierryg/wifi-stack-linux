#!/bin/sh
# gen-certs.sh [DIR] - generate a throw-away TEST PKI for EAP-TLS / PEAP in the
# lab: a CA, a server certificate (serverAuth, for the hostapd integrated EAP
# server or FreeRADIUS) and a client certificate (clientAuth, for an EAP-TLS
# supplicant). RSA-2048, 10-year validity, no passphrase on the keys.
#
#   sh examples/auth/gen-certs.sh /tmp/wifi/pki
#
# TEST CERTIFICATES ONLY. The private keys are throw-away and are committed in
# examples/auth/pki/ purely so the chapter's EAP exchange is reproducible. They
# authenticate nothing real: never deploy them, never trust this CA anywhere.
# SPDX-License-Identifier: BSD-3-Clause
set -eu

DIR=${1:-/tmp/wifi/pki}
DAYS=${DAYS:-3650}
mkdir -p "$DIR"
cd "$DIR"

CA_SUBJ="/O=Wi-Fi Lab TEST/CN=Wi-Fi Lab Test CA"
SRV_SUBJ="/O=Wi-Fi Lab TEST/CN=radius.lab.example"
CLI_SUBJ="/O=Wi-Fi Lab TEST/CN=user@lab"

# 1. self-signed CA ----------------------------------------------------------
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem \
    -days "$DAYS" -subj "$CA_SUBJ" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null

# 2. server certificate (EAP/RADIUS server side): extendedKeyUsage=serverAuth -
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr \
    -subj "$SRV_SUBJ" 2>/dev/null
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
    -out server.pem -days "$DAYS" -extfile /dev/stdin 2>/dev/null <<'EXT'
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:radius.lab.example
EXT

# 3. client certificate (EAP-TLS supplicant): extendedKeyUsage=clientAuth ------
openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr \
    -subj "$CLI_SUBJ" 2>/dev/null
openssl x509 -req -in client.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
    -out client.pem -days "$DAYS" -extfile /dev/stdin 2>/dev/null <<'EXT'
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=clientAuth
subjectAltName=email:user@lab
EXT

rm -f server.csr client.csr ca.srl
chmod 600 ./*.key 2>/dev/null || true
echo "[gen-certs: TEST PKI in $DIR: ca.pem, server.pem/key, client.pem/key]"
