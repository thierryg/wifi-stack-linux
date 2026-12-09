#!/usr/bin/env python3
"""kdf-demo.py -- ILLUSTRATIONS of the Wi-Fi key-derivation primitives.

These are teaching re-implementations run on FIXED, LAB-ONLY inputs so the reader
can see the shape of each computation. They are NOT extracted from a live session
and none of these values protects any real traffic:

  1. PMK from a passphrase: PBKDF2-HMAC-SHA1, 4096 iterations, 256-bit output
     (the WPA2-Personal PMK derivation, IEEE 802.11 / RFC 2898).
  2. The IEEE 802.11 PRF (HMAC-SHA1) expanding the PMK + nonces + MACs into the
     PTK, then splitting it into KCK | KEK | TK (WPA2-CCMP sizes).
  3. An elliptic-curve Diffie-Hellman exchange (NIST P-256 / group 19) via
     openssl, the shared-secret step at the heart of SAE and OWE: both sides
     reach the SAME secret, which then seeds the PMK.

Run inside the lab VM (openssl present):
    lab/vm.sh "python3 examples/crypto/kdf-demo.py" > results/crypto-kdf.txt
"""
import binascii
import hashlib
import hmac
import os
import subprocess
import tempfile

# Fixed lab-only inputs (NOT secret, NOT from any live network).
SSID = b"lab-wpa2"
PASSPHRASE = b"labpass123"
AA = bytes.fromhex("02000000 a000".replace(" ", ""))   # AP MAC (lab)
SA = bytes.fromhex("02000000 b000".replace(" ", ""))    # STA MAC (lab)
ANONCE = bytes.fromhex("aa" * 32)
SNONCE = bytes.fromhex("bb" * 32)


def hx(data: bytes) -> str:
    return binascii.hexlify(data).decode()


def prf(key: bytes, label: bytes, data: bytes, nbits: int) -> bytes:
    """IEEE 802.11 PRF-n built on HMAC-SHA1 (the WPA2 PTK expansion)."""
    out = b""
    i = 0
    while len(out) * 8 < nbits:
        msg = label + b"\x00" + data + bytes([i])
        out += hmac.new(key, msg, hashlib.sha1).digest()
        i += 1
    return out[: nbits // 8]


def demo_pmk() -> bytes:
    print("## 1. PMK = PBKDF2-HMAC-SHA1(passphrase, SSID, 4096, 32)  [WPA2-PSK]")
    pmk = hashlib.pbkdf2_hmac("sha1", PASSPHRASE, SSID, 4096, 32)
    print(f"   SSID        = {SSID.decode()}")
    print(f"   passphrase  = {PASSPHRASE.decode()}   (LAB-ONLY)")
    print(f"   PMK (256b)  = {hx(pmk)}")
    return pmk


def demo_ptk(pmk: bytes) -> None:
    print("\n## 2. PTK = PRF-384(PMK, 'Pairwise key expansion', MACs|Nonces)")
    data = min(AA, SA) + max(AA, SA) + min(ANONCE, SNONCE) + max(ANONCE, SNONCE)
    ptk = prf(pmk, b"Pairwise key expansion", data, 384)
    kck, kek, tk = ptk[:16], ptk[16:32], ptk[32:48]
    print(f"   PTK (384b)  = {hx(ptk)}")
    print(f"   KCK (128b)  = {hx(kck)}   (EAPOL-Key MIC key)")
    print(f"   KEK (128b)  = {hx(kek)}   (EAPOL-Key encryption key)")
    print(f"   TK  (128b)  = {hx(tk)}   (CCMP data key)")
    print("   (WPA3/SuiteB would use HMAC-SHA256/384 and longer KCK/KEK.)")


def demo_ecdh() -> None:
    print("\n## 3. ECDH over NIST P-256 (SAE/OWE group 19): shared secret match")
    try:
        with tempfile.TemporaryDirectory() as d:
            a = os.path.join(d, "a.pem")
            b = os.path.join(d, "b.pem")
            ap = os.path.join(d, "a.pub")
            bp = os.path.join(d, "b.pub")
            for key in (a, b):
                subprocess.run(["openssl", "ecparam", "-name", "prime256v1",
                                "-genkey", "-noout", "-out", key], check=True)
            for key, pub in ((a, ap), (b, bp)):
                subprocess.run(["openssl", "ec", "-in", key, "-pubout",
                                "-out", pub],
                               check=True, stderr=subprocess.DEVNULL)
            z_ab = subprocess.check_output(
                ["openssl", "pkeyutl", "-derive", "-inkey", a, "-peerkey", bp])
            z_ba = subprocess.check_output(
                ["openssl", "pkeyutl", "-derive", "-inkey", b, "-peerkey", ap])
            print(f"   shared secret (A side) = {hx(z_ab)[:48]}...")
            print(f"   shared secret (B side) = {hx(z_ba)[:48]}...")
            print(f"   match = {z_ab == z_ba}   "
                  "(this z seeds the PMK in OWE and SAE)")
    except (OSError, subprocess.CalledProcessError) as exc:
        print(f"   [openssl ECDH illustration skipped: {exc}]")


def main() -> None:
    print("ILLUSTRATION ONLY -- fixed lab inputs, protects no real traffic.\n")
    pmk = demo_pmk()
    demo_ptk(pmk)
    demo_ecdh()


if __name__ == "__main__":
    main()
