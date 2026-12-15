#!/usr/bin/env python3
"""Promote certificate-gated shared language packs into the iOS bundle.

The Android repository owns the shared English inventory and review evidence.
This tool validates the certificate and exact inventory before writing a
deterministic gzip resource.  It never translates or certifies text.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_NATIVE = ROOT.parent / "HolySteps-native"
RESOURCES = ROOT / "Resources"
MANIFEST = RESOURCES / "i18n-packs.json"
SUPPORTED = ("de", "es-419", "es-ES", "it")
PLACEHOLDER = __import__("re").compile(r"\{\d+\}")


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def load(path: Path):
    return json.loads(path.read_text("utf-8"))


def required_keys(path: Path) -> list[str]:
    return list(dict.fromkeys(
        line.replace("\\n", "\n").replace("\\u0020", " ")
        for line in path.read_text("utf-8").splitlines() if line
    ))


def compressed(data: bytes) -> bytes:
    output = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=output, compresslevel=9, mtime=0) as stream:
        stream.write(data)
    return output.getvalue()


def certified(native: Path, locale: str) -> tuple[bytes, bytes, dict]:
    work = native / "build" / "i18n-work" / locale
    required = native / "app" / "src" / "test" / "resources" / "i18n-required.txt"
    pack_path = work / f"{locale}.json"
    certificate_path = work / "certificate.json"
    if not pack_path.is_file() or not certificate_path.is_file():
        raise ValueError(f"{locale}: reviewed pack or certificate is missing")
    pack_bytes = pack_path.read_bytes()
    certificate_bytes = certificate_path.read_bytes()
    pack = json.loads(pack_bytes)
    certificate = json.loads(certificate_bytes)
    keys = required_keys(required)
    problems: list[str] = []
    if certificate.get("locale") != locale:
        problems.append("certificate locale mismatch")
    if certificate.get("pack_sha256") != sha(pack_bytes):
        problems.append("pack hash differs from certificate")
    if certificate.get("required_keys_sha256") != sha(required.read_bytes()):
        problems.append("inventory hash differs from certificate")
    if certificate.get("strings") != len(pack):
        problems.append("certificate string count mismatch")
    if set(pack) != set(keys):
        problems.append(f"pack key set differs (expected {len(keys)}, got {len(pack)})")
    if not isinstance(certificate.get("review_batches"), int) or certificate.get("review_batches", 0) <= 0:
        problems.append("review batches are not certified")
    terminology = certificate.get("terminology", {})
    if terminology.get("violations") != 0 or terminology.get("checked", 0) <= 0:
        problems.append("terminology certificate did not pass")
    for source in set(pack) & set(keys):
        target = pack[source]
        if not isinstance(target, str) or not target.strip():
            problems.append(f"blank translation: {source[:80]}")
            break
        if sorted(PLACEHOLDER.findall(source)) != sorted(PLACEHOLDER.findall(target)):
            problems.append(f"placeholder mismatch: {source[:80]}")
            break
    if problems:
        raise ValueError(f"{locale}: " + "; ".join(problems))
    return pack_bytes, certificate_bytes, certificate


def atomic(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_bytes(data)
    temporary.replace(path)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("locales", nargs="+", choices=SUPPORTED)
    parser.add_argument("--native", type=Path, default=DEFAULT_NATIVE)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    validated = {locale: certified(args.native, locale) for locale in args.locales}
    manifest = load(MANIFEST) if MANIFEST.is_file() else {"schema": 1, "packs": {}}
    for locale, (pack_bytes, certificate_bytes, certificate) in validated.items():
        archive = compressed(pack_bytes)
        manifest["packs"][locale] = {
            "status": "complete",
            "asset": f"{locale}.json.gz",
            "asset_sha256": sha(archive),
            "uncompressed_sha256": sha(pack_bytes),
            "certificate": f"i18n-certificates/{locale}.json",
            "certificate_sha256": sha(certificate_bytes),
            "strings": certificate["strings"],
            "review_batches": certificate["review_batches"],
        }
    print(("integrating" if args.apply else "would integrate") + ": " + ", ".join(args.locales))
    if not args.apply:
        return 0
    for locale, (pack_bytes, certificate_bytes, _) in validated.items():
        atomic(RESOURCES / f"{locale}.json.gz", compressed(pack_bytes))
        atomic(RESOURCES / "i18n-certificates" / f"{locale}.json", certificate_bytes)
    atomic(MANIFEST, (json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode())
    print("integrated certified iOS resources")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, KeyError, json.JSONDecodeError) as error:
        raise SystemExit(f"iOS localization integration refused: {error}")
