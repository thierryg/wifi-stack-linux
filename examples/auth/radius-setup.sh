#!/bin/sh
# radius-setup.sh - configure FreeRADIUS in a throw-away wifi-auth- container,
# then boot the lab VM to run the real RADIUS exchange (radius-run.sh).
#
# FreeRADIUS is not in the base lab image, so this is NOT part of "make lab".
# Run it from the project root, streaming the tree into a wifi-auth- container
# that already has freeradius installed (the container has /dev/kvm):
#
#   tar cf - lab examples | docker run --rm -i --name wifi-auth-radius \
#       --device /dev/kvm lab/wifi:7.3 sh -c '
#         apt-get update >/dev/null 2>&1 &&
#         DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
#             freeradius freeradius-utils openssl >/dev/null 2>&1 &&
#         tar xf - && sh examples/auth/radius-setup.sh &&
#         tar cf - results' | tar xf -
#
# Everything edited here is the stock Debian raddb at /etc/freeradius/3.0,
# writable in the container (read-only once the VM boots), so the edits must
# happen HERE, before lab/vm.sh. TEST credentials/certs only.
# SPDX-License-Identifier: BSD-3-Clause
set -eu

RADDB=/etc/freeradius/3.0
PKI=/work/examples/auth/pki
SRC=examples/auth/radius

command -v freeradius >/dev/null 2>&1 || {
    echo "radius-setup: freeradius is not installed (see the header)"; exit 1; }

# 1. EAP module: point straight at our test PKI (separate cert + key files, the
#    exact files hostapd's integrated server used), no key passphrase, PEAP
#    first. Absolute /work paths resolve the same in the container and the VM.
openssl dhparam -out "$RADDB/certs/dh" 2048 >/dev/null 2>&1
EAP=$RADDB/mods-available/eap
sed -i 's|^\([[:space:]]*\)private_key_password = .*|\1private_key_password =|'            "$EAP"
sed -i "s|^\\([[:space:]]*\\)private_key_file = .*|\\1private_key_file = $PKI/server.key|"  "$EAP"
sed -i "s|^\\([[:space:]]*\\)certificate_file = .*|\\1certificate_file = $PKI/server.pem|"  "$EAP"
sed -i "s|^\\([[:space:]]*\\)ca_file = .*|\\1ca_file = $PKI/ca.pem|"                        "$EAP"
sed -i 's|^\([[:space:]]*\)default_eap_type = .*|\1default_eap_type = peap|'                "$EAP"

# 3. test users (PAP + PEAP-MSCHAPv2) into the files module's authorize --------
AUTHZ=$RADDB/mods-config/files/authorize
{
    echo 'bob         Cleartext-Password := "test"'
    echo 'peapuser    Cleartext-Password := "peappass"'
} >> "$AUTHZ"

# 4. the AP as a RADIUS client, with Message-Authenticator required -----------
cp "$SRC/clients.conf" "$RADDB/clients.conf"

# 5. run as root in the VM so /var/log + /var/run perms are not an issue -------
sed -i 's|^\([[:space:]]*\)user = .*|\1user = root|;  s|^\([[:space:]]*\)group = .*|\1group = root|' \
    "$RADDB/radiusd.conf"

# sanity: does the config parse?
if freeradius -XC >/tmp/radius-check.log 2>&1; then
    echo "[radius-setup: configuration OK]"
else
    echo "[radius-setup: config check FAILED]"; tail -15 /tmp/radius-check.log; exit 1
fi

# 6. boot the lab VM and run the exchange -------------------------------------
exec lab/vm.sh "sh examples/auth/radius-run.sh"
