#!/usr/bin/env python3
"""Regenerate keys.py from a copy of hpwnr's src/keys.rs.

The key material is public (it is embedded in the Happ / v2RayTun clients and
republished by the hpwnr project). This script only re-serialises the Rust
tables into Python.

Usage:
    python tools/build_keys.py /path/to/hpwnr/src/keys.rs
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "keys.py"


def rust_unescape(text: str) -> str:
    out = bytearray()
    i = 0
    escapes = {
        "n": 10, "r": 13, "t": 9, "0": 0,
        '"': 34, "'": 39, "\\": 92,
    }
    while i < len(text):
        ch = text[i]
        if ch == "\\" and i + 1 < len(text):
            nxt = text[i + 1]
            if nxt in escapes:
                out.append(escapes[nxt])
                i += 2
                continue
        out.extend(ch.encode("utf-8"))
        i += 1
    return out.decode("latin-1")


def quote(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def extract(source: str) -> dict[str, object]:
    def block(pattern: str) -> str:
        match = re.search(pattern, source, re.S)
        if not match:
            raise SystemExit(f"pattern not found: {pattern}")
        return match.group(1)

    pkcs1_block = block(r"PKCS1_KEYS:\s*\[&str;\s*4\]\s*=\s*\[(.*?)\];")
    pkcs1 = re.findall(r'"([A-Za-z0-9+/=]+)"', pkcs1_block)

    crypt5 = re.findall(
        r'\("([a-z0-9]{8})",\s*"([A-Za-z0-9+/=]+)"\)',
        block(r"CRYPT5_PKCS8:.*?=\s*&\[(.*?)\n\];"),
    )
    v2 = re.findall(
        r'\("([a-zA-Z0-9]+)",\s*"([A-Za-z0-9+/=]+)"\)',
        block(r"V2_KEYS:.*?=\s*&\[(.*?)\n\];"),
    )
    aes = re.findall(
        r'\("(key\d{2})",\s*\*b"((?:[^"\\]|\\.)*)"\)',
        block(r"AES_GCM_KEYS:.*?=\s*&\[(.*?)\n\];"),
    )

    if len(pkcs1) != 4 or not crypt5 or not v2 or not aes:
        raise SystemExit(
            f"unexpected keys.rs layout: pkcs1={len(pkcs1)} crypt5={len(crypt5)} "
            f"v2={len(v2)} aes={len(aes)}"
        )

    aes_hex = {}
    for key_id, raw in aes:
        value = rust_unescape(raw)
        data = value.encode("latin-1")
        if len(data) != 16:
            raise SystemExit(f"{key_id}: expected 16 bytes, got {len(data)}")
        aes_hex[key_id] = data.hex()

    return {"pkcs1": pkcs1, "crypt5": crypt5, "v2": v2, "aes": aes_hex}


def render(data: dict[str, object]) -> str:
    lines = [
        '"""RSA and AES key material used by Happ / v2RayTun subscriptions.',
        "",
        "Auto-generated from the public hpwnr key table (src/keys.rs).",
        "Do not edit by hand; regenerate with tools/build_keys.py.",
        '"""',
        "",
        "# crypt..crypt4: RSA PKCS#1 DER, base64 (0=crypt, 1=crypt2, 2=crypt3, 3=crypt4)",
        "PKCS1_KEYS = [",
    ]
    lines += [f"    {quote(k)}," for k in data["pkcs1"]]
    lines += ["]", "", "# crypt5: RSA PKCS#8 DER, base64, keyed by an 8-character marker", "CRYPT5_KEYS = {"]
    lines += [f"    {quote(k)}: {quote(v)}," for k, v in data["crypt5"]]
    lines += ["}", "", "# v2raytun: RSA PKCS#8 DER, base64", "V2_KEYS = {"]
    lines += [f"    {quote(k)}: {quote(v)}," for k, v in data["v2"]]
    lines += ["}", "", "# AES-128-GCM subscription-body keys, stored as hex (16 bytes each)", "AES_GCM_KEYS = {"]
    lines += [f"    {quote(k)}: {quote(v)}," for k, v in data["aes"].items()]
    lines += ["}", ""]
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2
    source = Path(argv[1]).read_text(encoding="utf-8", errors="replace")
    rendered = render(extract(source))
    OUT.write_text(rendered, encoding="utf-8")
    print(f"Wrote {OUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))