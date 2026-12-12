#!/usr/bin/env python3
"""Writes the shared own-backup test vector (OWN-BACKUP-CONTRACT.md section 1) exactly as the iPhone app makes a
backup file: header "HSB1 ios <unix-seconds>\n" + the sealed blob the app PUT to /backup/:lookup until now.
Seal: PBKDF2-HMAC-SHA256(code, "HolySteps backup v1", 120000, 64 bytes): key = [0:32], lookup = hex([32:48]),
secret = sha256([48:64]) hex. Blob = "HSV" 0x01 + 12-byte nonce + AES-256-GCM(ciphertext + 16-byte tag), AAD =
"holysteps-backup-ios-v1:<lookup>". Plaintext = raw DEFLATE (RFC 1951, Apple's COMPRESSION_ZLIB, no zlib header) of
the iOS snapshot JSON: {"v":1,"platform":"ios","defaults":<base64 binary plist>,"files":{},"keychain":{},"createdAt":ms}."""
import os, sys, json, base64, hashlib, plistlib, zlib
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
A = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
def b32(b):
    out, buf, bits = "", 0, 0
    for x in b:
        buf = (buf << 8) | x; bits += 8
        while bits >= 5: out += A[(buf >> (bits - 5)) & 31]; bits -= 5
        buf &= (1 << bits) - 1
    if bits: out += A[(buf << (5 - bits)) & 31]
    return out
code = b32(bytes.fromhex("4c1f0e2a9b7d3e5f60718293a4b5c6"))
dk = hashlib.pbkdf2_hmac("sha256", code.encode(), b"HolySteps backup v1", 120000, 64)
key, lookup = dk[:32], dk[32:48].hex()
secret = hashlib.sha256(dk[48:64]).hexdigest()
created = 1765497600  # 2025-12-12T00:00:00Z
defaults = {"name": "Test Vector", "stepGoal": 7777, "onboarded": True, "readDays": ["2025-12-10", "2025-12-11"]}
snap = {"v": 1, "platform": "ios", "defaults": base64.b64encode(plistlib.dumps(defaults, fmt=plistlib.FMT_BINARY)).decode(),
        "files": {}, "keychain": {}, "createdAt": created * 1000}
plain = json.dumps(snap, separators=(",", ":")).encode()
c = zlib.compressobj(9, zlib.DEFLATED, -15); z = c.compress(plain) + c.flush()
nonce = bytes.fromhex("000102030405060708090a0b")
ctx = f"holysteps-backup-ios-v1:{lookup}"
sealed = b"HSV\x01" + nonce + AESGCM(key).encrypt(nonce, z, ctx.encode())
header = f"HSB1 ios {created}\n"
f = header.encode() + sealed
out = {"about": "Own backup test vector (OWN-BACKUP-CONTRACT.md 1), made the way the iPhone app writes HolySteps-backup.hsb. "
                 "Restore = strip the header line, open the rest with the recovery code exactly as a server restore does.",
       "recoveryCode": code, "recoveryCodeGrouped": "-".join(code[i:i+4] for i in range(0, 24, 4)),
       "header": header, "platform": "ios", "createdAtSeconds": created,
       "lookup": lookup, "backupAuth": secret, "sealContext": ctx,
       "compression": "raw DEFLATE (RFC 1951, Apple COMPRESSION_ZLIB; no zlib or gzip header)",
       "payloadFormat": "iOS snapshot JSON: defaults is a base64 binary property list",
       "expectedDefaults": defaults,
       "fileBase64": base64.b64encode(f).decode()}
json.dump(out, open(sys.argv[1], "w"), indent=2); print(code, lookup, len(f))
