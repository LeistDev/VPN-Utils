#!/usr/bin/env python3
"""
HappDecrypt — decrypt Happ / v2RayTun subscription links.

Supports every `happ://crypt*` generation, `v2raytun://crypt/`, the
`happ://add/` / `v2raytun://import/` / `incy://` wrappers, links embedded in
https URLs, and the AES-128-GCM layer that Happ servers put on subscription
bodies (`?key=keyNN` + `Encrypt-Tag`).

Interactive menu:   python happ_decrypt.py
One-shot mode:      python happ_decrypt.py "happ://crypt5/..."
Self-test:          python happ_decrypt.py --self-test

Interface languages: English, Russian, Chinese.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import urllib.parse
import urllib.request
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Optional

try:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM, ChaCha20Poly1305
    from cryptography.hazmat.primitives.asymmetric import padding
    from cryptography.hazmat.primitives.serialization import load_der_private_key
except ImportError:  # handled with a localized message in main()
    AESGCM = ChaCha20Poly1305 = padding = load_der_private_key = None

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from keys import AES_GCM_KEYS, CRYPT5_KEYS, PKCS1_KEYS, V2_KEYS

APP_NAME = "HappDecrypt"
APP_VERSION = "1.0.0"
AES_GCM_IV = b"kkkkkkkkkkkk"

HAPP_PREFIXES = (
    ("happ://crypt5/", "crypt5"),
    ("happ://crypt4/", "crypt4"),
    ("happ://crypt3/", "crypt3"),
    ("happ://crypt2/", "crypt2"),
    ("happ://crypt/", "crypt"),
)
V2_PREFIX = "v2raytun://crypt/"
WRAPPERS = ("happ://add/", "v2raytun://import/", "incy://add/", "incy://import/")
LEGACY_ORDER = ["crypt", "crypt2", "crypt3", "crypt4"]


# ---------------------------------------------------------------------------
# Errors
# ---------------------------------------------------------------------------

class HappError(Exception):
    """A link was recognized but could not be decrypted."""


# ---------------------------------------------------------------------------
# Base64 and byte helpers
# ---------------------------------------------------------------------------

def b64_decode_flexible(text: str) -> bytes:
    """Accept standard and URL-safe base64, ignore whitespace, fix padding."""
    clean = "".join(text.split()).replace("-", "+").replace("_", "/")
    clean += "=" * (-len(clean) % 4)
    return base64.b64decode(clean)


def ascii_bytes(text: str) -> bytes:
    return text.encode("ascii")


def swap_pairs(data: bytes) -> bytes:
    """Swap adjacent byte pairs (ABCD -> BADC). Self-inverse."""
    buf = bytearray(data)
    for i in range(0, len(buf) - 1, 2):
        buf[i], buf[i + 1] = buf[i + 1], buf[i]
    return bytes(buf)


def block_pair_swap(data: bytes) -> bytes:
    """Swap the two halves of every 4-byte block (ABCD -> CDAB). Self-inverse."""
    buf = bytearray(data)
    full = len(buf) - (len(buf) % 4)
    for i in range(0, full, 4):
        buf[i], buf[i + 2] = buf[i + 2], buf[i]
        buf[i + 1], buf[i + 3] = buf[i + 3], buf[i + 1]
    return bytes(buf)


# ---------------------------------------------------------------------------
# RSA
# ---------------------------------------------------------------------------

@lru_cache(maxsize=None)
def load_rsa_key(b64_der: str):
    if load_der_private_key is None:
        raise HappError("cryptography is not installed")
    der = b64_decode_flexible(b64_der)
    try:
        # The key table is trusted; skip the expensive consistency check.
        return load_der_private_key(
            der, password=None, unsafe_skip_rsa_key_validation=True
        )
    except TypeError:  # older cryptography without the keyword
        return load_der_private_key(der, password=None)
    except Exception as exc:  # noqa: BLE001 - normalize library errors
        raise HappError(f"invalid RSA key: {exc}") from exc


def rsa_decrypt_block(key, block: bytes) -> bytes:
    return key.decrypt(block, padding.PKCS1v15())


# ---------------------------------------------------------------------------
# AEAD helpers
# ---------------------------------------------------------------------------

def chacha_decrypt(key: bytes, nonce: bytes, ciphertext_with_tag: bytes,
                   aad: bytes = b"") -> bytes:
    if ChaCha20Poly1305 is None:
        raise HappError("cryptography is not installed")
    try:
        return ChaCha20Poly1305(key).decrypt(nonce, ciphertext_with_tag, aad)
    except Exception as exc:  # noqa: BLE001
        raise HappError(f"ChaCha20-Poly1305: {exc}") from exc


def aes_gcm_decrypt(key: bytes, iv: bytes, ciphertext: bytes, tag: bytes,
                    aad: bytes = b"") -> bytes:
    if AESGCM is None:
        raise HappError("cryptography is not installed")
    try:
        return AESGCM(key).decrypt(iv, ciphertext + tag, aad)
    except Exception as exc:  # noqa: BLE001
        raise HappError(f"AES-128-GCM: {exc}") from exc


# ---------------------------------------------------------------------------
# Link formats
# ---------------------------------------------------------------------------

def classify_link(link: str) -> tuple[str, Optional[str], str]:
    """Return (kind, mode, payload)."""
    text = link.strip()
    if text.lower().startswith(V2_PREFIX):
        return "v2raytun", "v2raytun", text[len(V2_PREFIX):]
    for prefix, mode in HAPP_PREFIXES:
        if text.lower().startswith(prefix):
            return "happ", mode, text[len(prefix):]
    return "plain", None, text


def crypt5_marker(payload: str) -> Optional[str]:
    shuffled = block_pair_swap(ascii_bytes(payload))
    if len(shuffled) < 8:
        return None
    return (shuffled[:4] + shuffled[-4:]).decode("ascii", "replace")


def decrypt_crypt_legacy(ordinal: int, payload: str) -> str:
    key = load_rsa_key(PKCS1_KEYS[ordinal])
    ciphertext = b64_decode_flexible(payload)
    if not ciphertext:
        raise HappError("crypt: empty ciphertext")
    block_size = key.key_size // 8
    if len(ciphertext) % block_size:
        raise HappError(
            f"crypt: ciphertext length {len(ciphertext)} is not a multiple of {block_size}"
        )
    parts = [
        rsa_decrypt_block(key, ciphertext[off:off + block_size])
        for off in range(0, len(ciphertext), block_size)
    ]
    return b"".join(parts).decode("utf-8", "replace")


def _crypt5_body(body: bytes, key, salted: bool) -> str:
    nonce = body[:12]
    if salted:
        if len(body) < 22:
            raise HappError("crypt5: salted header too short")
        salt = body[14:22]
        pos = 22
    else:
        salt = None
        pos = 12

    rest = body[pos:]
    digits = 0
    while digits < len(rest) and 0x30 <= rest[digits] <= 0x39:
        digits += 1
    if digits == 0:
        raise HappError("crypt5: segment length missing")

    seg_len = int(rest[:digits].decode("ascii"))
    if len(rest) < digits + 1:
        raise HappError("crypt5: segment truncated")

    packed = rest[digits:]
    if not packed or seg_len > len(packed) - 1:
        raise HappError("crypt5: segment truncated")
    url_b64 = packed[1:1 + seg_len]
    rsa_cipher = packed[1 + seg_len:]

    rsa_plain = rsa_decrypt_block(key, b64_decode_flexible(rsa_cipher.decode("ascii")))
    chacha_value = b64_decode_flexible(swap_pairs(rsa_plain).decode("ascii"))
    if len(chacha_value) != 32:
        raise HappError(f"crypt5: unexpected ChaCha key length {len(chacha_value)}")

    if salt is not None:
        chacha_key = bytes(v ^ salt[i % 8] for i, v in enumerate(chacha_value))
    else:
        chacha_key = chacha_value

    intermediate = chacha_decrypt(
        chacha_key, nonce, b64_decode_flexible(url_b64.decode("ascii"))
    )
    final = b64_decode_flexible(swap_pairs(intermediate).decode("ascii"))
    return final.decode("utf-8", "replace")


def decrypt_crypt5(payload: str) -> str:
    shuffled = block_pair_swap(ascii_bytes(payload))
    if len(shuffled) < 8:
        raise HappError("crypt5: payload too short")

    marker = (shuffled[:4] + shuffled[-4:]).decode("ascii", "replace")
    body = shuffled[4:-4]
    if len(body) < 13:
        raise HappError("crypt5: body too short")

    key_b64 = CRYPT5_KEYS.get(marker)
    if key_b64 is None:
        raise HappError(f"crypt5: unknown key marker {marker!r}")
    key = load_rsa_key(key_b64)

    # In the salted layout body[12] starts a letter-only tag, so a digit there
    # means the legacy layout.
    prefer_salted = not (0x30 <= body[12] <= 0x39)
    layouts = (True, False) if prefer_salted else (False, True)

    errors = []
    for salted in layouts:
        try:
            return _crypt5_body(body, key, salted)
        except Exception as exc:  # noqa: BLE001 - try the other layout
            errors.append(f"salted={salted}: {exc}")
    raise HappError("crypt5: decryption failed [" + " | ".join(errors) + "]")


def decrypt_v2raytun(payload: str) -> str:
    ciphertext = b64_decode_flexible(payload)
    if not ciphertext:
        raise HappError("v2raytun: empty ciphertext")

    last_error = None
    for name in ("crypt3", "crypt4", "key3"):
        try:
            key = load_rsa_key(V2_KEYS[name])
            block_size = key.key_size // 8
            if len(ciphertext) % block_size:
                continue
            parts = [
                rsa_decrypt_block(key, ciphertext[off:off + block_size])
                for off in range(0, len(ciphertext), block_size)
            ]
            text = b"".join(parts).decode("utf-8").strip()
            if urllib.parse.urlsplit(text).scheme and "://" in text:
                return text
        except Exception as exc:  # noqa: BLE001
            last_error = exc
    detail = f" ({last_error})" if last_error else ""
    raise HappError(f"v2raytun: no embedded key decrypted the payload{detail}")


# ---------------------------------------------------------------------------
# Wrappers and embedded links
# ---------------------------------------------------------------------------

def _looks_like_scheme(text: str) -> bool:
    head = text.strip()
    if "://" not in head:
        return False
    scheme = head.split("://", 1)[0]
    return bool(scheme) and scheme[0].isalpha() and all(
        c.isalnum() or c in "+.-" for c in scheme
    )


def _carve(candidate: str) -> str:
    for sep in (" ", "&", "#", '"', "'", "<", ">", "\\", "|", "^", "{", "}", "[", "]"):
        cut = candidate.find(sep)
        if cut >= 0:
            candidate = candidate[:cut]
    return candidate


def resolve_link(link: str) -> str:
    """Unwrap add/import links and links embedded in an https URL."""
    current = link.strip()

    for wrapper in WRAPPERS:
        if current.lower().startswith(wrapper):
            rest = current[len(wrapper):]
            if "%" in rest:
                rest = urllib.parse.unquote(rest)
            if _looks_like_scheme(rest):
                return rest.strip()
            try:
                decoded = b64_decode_flexible(rest).decode("utf-8")
                if _looks_like_scheme(decoded):
                    return decoded.strip()
            except Exception:  # noqa: BLE001 - not base64, return as-is
                pass
            return rest.strip()

    if current.lower().startswith(("http://", "https://")):
        scan = current
        for _ in range(3):
            lowered = scan.lower()
            index = -1
            for scheme in ("happ://", "v2raytun://", "incy://"):
                found = lowered.find(scheme)
                if found >= 0 and (index < 0 or found < index):
                    index = found
            if index >= 0:
                candidate = urllib.parse.unquote(_carve(scan[index:]))
                if _looks_like_scheme(candidate):
                    return candidate
            if "%" not in scan:
                break
            scan = urllib.parse.unquote(scan)

    return current


@dataclass
class LinkInfo:
    input: str
    resolved: str
    kind: str
    mode: Optional[str]
    payload_length: int
    marker: Optional[str] = None


def inspect_link(link: str) -> LinkInfo:
    resolved = resolve_link(link)
    kind, mode, payload = classify_link(resolved)
    marker = crypt5_marker(payload) if mode == "crypt5" else None
    return LinkInfo(link, resolved, kind, mode, len(payload), marker)


def decrypt_link(link: str) -> str:
    """Decrypt one link (wrappers resolved first). Returns the plaintext URL."""
    resolved = resolve_link(link)
    kind, mode, payload = classify_link(resolved)
    if kind == "happ":
        if mode == "crypt5":
            return decrypt_crypt5(payload)
        return decrypt_crypt_legacy(LEGACY_ORDER.index(mode), payload)
    if kind == "v2raytun":
        return decrypt_v2raytun(payload)
    return resolved


# ---------------------------------------------------------------------------
# HTTP subscription bodies (AES-128-GCM)
# ---------------------------------------------------------------------------

def url_key_id(url: str) -> Optional[str]:
    query = urllib.parse.urlsplit(url).query
    for key, value in urllib.parse.parse_qsl(query):
        if key == "key":
            return value
    return None


def fetch_subscription(url: str, hwid: Optional[str] = None,
                       user_agent: Optional[str] = None) -> tuple[str, bool]:
    """Fetch a subscription. Returns (text, was_encrypted).

    An encrypted input link is decrypted first, so `--fetch` also accepts
    happ://crypt... and happ://add/ links.
    """
    resolved = resolve_link(url)
    kind, _, _ = classify_link(resolved)
    if kind != "plain":
        resolved = decrypt_link(resolved)
    url = resolved

    headers = {}
    if user_agent:
        headers["User-Agent"] = resolve_user_agent(user_agent)
    if hwid:
        headers["X-HWID"] = hwid

    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=30) as response:
        tag = response.headers.get("Encrypt-Tag")
        body = response.read()

    key_id = url_key_id(url)
    if key_id and tag and key_id in AES_GCM_KEYS:
        key = bytes.fromhex(AES_GCM_KEYS[key_id])
        ciphertext = b64_decode_flexible(body.decode("utf-8", "replace"))
        tag_bytes = b64_decode_flexible(tag)
        plain = aes_gcm_decrypt(key, AES_GCM_IV, ciphertext, tag_bytes)
        return plain.decode("utf-8", "replace"), True

    return body.decode("utf-8", "replace"), False


def resolve_user_agent(value: str) -> str:
    aliases = {
        "happ": "Happ/4.10.1",
        "incy": "INCY/3.9.9",
        "v2": "v2raytun/android",
        "v2r": "v2raytun/android",
        "v2ray": "v2raytun/android",
        "v2raytun": "v2raytun/android",
    }
    return aliases.get(value.lower(), value)


# ---------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------

def run_self_test(vectors_path: Path, verbose: bool = True) -> bool:
    results: list[tuple[str, bool, str]] = []

    def check(name: str, fn) -> None:
        try:
            ok, detail = fn()
            results.append((name, ok, detail))
        except Exception as exc:  # noqa: BLE001
            results.append((name, False, str(exc)))

    def gcm_case1():
        key = bytes(16)
        iv = bytes(12)
        tag = bytes.fromhex("58e2fccefa7e3061367f1d57a4e7455a")
        out = aes_gcm_decrypt(key, iv, b"", tag)
        return out == b"", "empty plaintext authenticates"

    def gcm_case2():
        key = bytes(16)
        iv = bytes(12)
        ct = bytes.fromhex("0388dace60b6a392f328c2b971b2fe78")
        tag = bytes.fromhex("ab6e47d42cec13bdf53a67b21257bddf")
        return aes_gcm_decrypt(key, iv, ct, tag) == bytes(16), "one zero block authenticates"

    def chacha_rfc():
        key = bytes.fromhex(
            "808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f"
        )
        nonce = bytes.fromhex("070000004041424344454647")
        aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
        ct = bytes.fromhex(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6"
            "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36"
            "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
            "3ff4def08e4b7a9de576d26586cec64b6116"
        )
        tag = bytes.fromhex("1ae10b594f09e26a7e902ecbd0600691")
        plain = chacha_decrypt(key, nonce, ct + tag, aad)
        expected = (
            b"Ladies and Gentlemen of the class of '99: If I could offer you only "
            b"one tip for the future, sunscreen would be it."
        )
        return plain == expected, "published ciphertext + tag, with AAD"

    check("AES-128-GCM NIST case 1", gcm_case1)
    check("AES-128-GCM NIST case 2", gcm_case2)
    check("ChaCha20-Poly1305 RFC 8439 2.8.2", chacha_rfc)

    if vectors_path.exists():
        vectors = json.loads(vectors_path.read_text(encoding="utf-8"))
        for vector in vectors:
            def vector_case(v=vector):
                got = decrypt_link(v["link"])
                return got == v["plain"], "ok" if got == v["plain"] else f"got: {got}"
            check(f"vector {vector['mode']}", vector_case)
    else:
        results.append(("vectors", False, f"missing {vectors_path}"))

    passed = sum(1 for _, ok, _ in results if ok)
    failed = len(results) - passed
    if verbose:
        print()
        print(f"  Self-test: {passed} passed, {failed} failed")
        for name, ok, detail in results:
            status = "ok  " if ok else "FAIL"
            print(f"  [{status}] {name:<38} {detail}")
    return failed == 0


# ---------------------------------------------------------------------------
# Interface languages
# ---------------------------------------------------------------------------

STRINGS: dict[str, dict[str, str]] = {
    "en": {
        "choose_lang": "Choose interface language",
        "tagline": "Happ / v2RayTun subscription decryptor",
        "menu_title": "Main menu",
        "m_decrypt": "Decrypt a link",
        "m_exit": "Exit",
        "m_file": "Decrypt links from a file",
        "m_fetch": "Fetch an encrypted subscription over HTTP",
        "m_inspect": "Inspect a link (without decrypting)",
        "m_selftest": "Run self-test",
        "m_lang": "Change language",
        "m_help": "Help and supported formats",
        "prompt_choice": "Select an item: ",
        "prompt_link": "Paste a happ:// or v2raytun:// link: ",
        "prompt_file": "Path to a file (one link per line): ",
        "prompt_url": "Subscription URL: ",
        "prompt_hwid": "X-HWID header (optional): ",
        "prompt_ua": "User-Agent [happ] (optional): ",
        "invalid_choice": "No such item. Enter a number from the menu.",
        "press_enter": "Press Enter to continue...",
        "bye": "Bye.",
        "result": "Result:",
        "error": "Error:",
        "not_encrypted": "Not an encrypted link. Resolved value:",
        "fetching": "Requesting {url} ...",
        "fetch_ok": "Decrypted response:",
        "plain_body": "Server returned plain (unencrypted) content:",
        "detect_kind": "Kind",
        "detect_mode": "Format",
        "detect_marker": "Key marker",
        "detect_len": "Payload length",
        "file_not_found": "File not found: {path}",
        "no_links": "No links found.",
        "selftest_title": "Running self-test...",
        "selftest_pass": "All checks passed.",
        "selftest_fail": "Some checks failed; see details above.",
        "missing_crypto": (
            'The "cryptography" package is required.\n'
            "Install it with:  pip install cryptography"
        ),
        "cancelled": "Cancelled.",
        "line_error": "line {n}: {err}",
        "decrypted_count": "Done: {ok} decrypted, {fail} failed.",
        "hint_link": "Example: happ://crypt5/iaii...",
        "help": (
            "Supported formats\n"
            "  1. happ://crypt/    RSA-1024, PKCS#1 v1.5\n"
            "  2. happ://crypt2/   RSA-4096, PKCS#1 v1.5\n"
            "  3. happ://crypt3/   RSA-4096, PKCS#1 v1.5\n"
            "  4. happ://crypt4/   RSA-4096, PKCS#1 v1.5\n"
            "  5. happ://crypt5/   RSA-4096 + ChaCha20-Poly1305\n"
            "  6. v2raytun://crypt/  RSA-4096, PKCS#1 v1.5\n"
            "\n"
            "Wrappers resolved automatically:\n"
            "  happ://add/, v2raytun://import/, incy://add/, incy://import/\n"
            "  and happ:// links embedded in an https URL.\n"
            "\n"
            "AES-128-GCM bodies: use item 4 with a ?key=keyNN URL.\n"
            "\n"
            "Command line:\n"
            '  python happ_decrypt.py "happ://crypt5/..."\n'
            "  python happ_decrypt.py --file links.txt\n"
            "  python happ_decrypt.py --self-test"
        ),
    },
    "ru": {
        "choose_lang": "Выберите язык интерфейса",
        "tagline": "Дешифратор подписок Happ / v2RayTun",
        "menu_title": "Главное меню",
        "m_decrypt": "Расшифровать ссылку",
        "m_exit": "Выход",
        "m_file": "Расшифровать ссылки из файла",
        "m_fetch": "Скачать зашифрованную подписку по HTTP",
        "m_inspect": "Показать информацию о ссылке (без расшифровки)",
        "m_selftest": "Запустить самопроверку",
        "m_lang": "Сменить язык",
        "m_help": "Справка и поддерживаемые форматы",
        "prompt_choice": "Выберите пункт: ",
        "prompt_link": "Вставьте ссылку happ:// или v2raytun://: ",
        "prompt_file": "Путь к файлу (одна ссылка в строке): ",
        "prompt_url": "URL подписки: ",
        "prompt_hwid": "Заголовок X-HWID (необязательно): ",
        "prompt_ua": "User-Agent [happ] (необязательно): ",
        "invalid_choice": "Такого пункта нет. Введите номер из меню.",
        "press_enter": "Нажмите Enter, чтобы продолжить...",
        "bye": "До встречи.",
        "result": "Результат:",
        "error": "Ошибка:",
        "not_encrypted": "Это не зашифрованная ссылка. Получено:",
        "fetching": "Запрос {url} ...",
        "fetch_ok": "Расшифрованный ответ:",
        "plain_body": "Сервер вернул незашифрованное содержимое:",
        "detect_kind": "Тип",
        "detect_mode": "Формат",
        "detect_marker": "Маркер ключа",
        "detect_len": "Длина payload",
        "file_not_found": "Файл не найден: {path}",
        "no_links": "Ссылки не найдены.",
        "selftest_title": "Запуск самопроверки...",
        "selftest_pass": "Все проверки пройдены.",
        "selftest_fail": "Некоторые проверки не пройдены; подробности выше.",
        "missing_crypto": (
            'Нужен пакет "cryptography".\n'
            "Установите его:  pip install cryptography"
        ),
        "cancelled": "Отменено.",
        "line_error": "строка {n}: {err}",
        "decrypted_count": "Готово: {ok} расшифровано, {fail} с ошибкой.",
        "hint_link": "Пример: happ://crypt5/iaii...",
        "help": (
            "Поддерживаемые форматы\n"
            "  1. happ://crypt/    RSA-1024, PKCS#1 v1.5\n"
            "  2. happ://crypt2/   RSA-4096, PKCS#1 v1.5\n"
            "  3. happ://crypt3/   RSA-4096, PKCS#1 v1.5\n"
            "  4. happ://crypt4/   RSA-4096, PKCS#1 v1.5\n"
            "  5. happ://crypt5/   RSA-4096 + ChaCha20-Poly1305\n"
            "  6. v2raytun://crypt/  RSA-4096, PKCS#1 v1.5\n"
            "\n"
            "Обёртки разворачиваются автоматически:\n"
            "  happ://add/, v2raytun://import/, incy://add/, incy://import/\n"
            "  и ссылки happ://, вложенные в https-URL.\n"
            "\n"
            "Тела AES-128-GCM: пункт 4 и URL с ?key=keyNN.\n"
            "\n"
            "Командная строка:\n"
            '  python happ_decrypt.py "happ://crypt5/..."\n'
            "  python happ_decrypt.py --file links.txt\n"
            "  python happ_decrypt.py --self-test"
        ),
    },
    "zh": {
        "choose_lang": "选择界面语言",
        "tagline": "Happ / v2RayTun 订阅解密器",
        "menu_title": "主菜单",
        "m_decrypt": "解密一条链接",
        "m_exit": "退出",
        "m_file": "从文件解密多条链接",
        "m_fetch": "通过 HTTP 获取加密订阅",
        "m_inspect": "查看链接信息（不解密）",
        "m_selftest": "运行自检",
        "m_lang": "切换语言",
        "m_help": "帮助和支持的格式",
        "prompt_choice": "请选择：",
        "prompt_link": "粘贴 happ:// 或 v2raytun:// 链接：",
        "prompt_file": "文件路径（每行一条链接）：",
        "prompt_url": "订阅 URL：",
        "prompt_hwid": "X-HWID 请求头（可选）：",
        "prompt_ua": "User-Agent [happ]（可选）：",
        "invalid_choice": "没有这个选项，请输入菜单中的数字。",
        "press_enter": "按 Enter 继续...",
        "bye": "再见。",
        "result": "结果：",
        "error": "错误：",
        "not_encrypted": "这不是加密链接。解析结果：",
        "fetching": "正在请求 {url} ...",
        "fetch_ok": "解密后的响应：",
        "plain_body": "服务器返回未加密内容：",
        "detect_kind": "类型",
        "detect_mode": "格式",
        "detect_marker": "密钥标记",
        "detect_len": "负载长度",
        "file_not_found": "找不到文件：{path}",
        "no_links": "没有找到链接。",
        "selftest_title": "正在运行自检...",
        "selftest_pass": "全部检查通过。",
        "selftest_fail": "部分检查失败，详情见上方。",
        "missing_crypto": (
            '需要 "cryptography" 包。\n'
            "请安装：  pip install cryptography"
        ),
        "cancelled": "已取消。",
        "line_error": "第 {n} 行：{err}",
        "decrypted_count": "完成：成功 {ok}，失败 {fail}。",
        "hint_link": "示例：happ://crypt5/iaii...",
        "help": (
            "支持的格式\n"
            "  1. happ://crypt/    RSA-1024, PKCS#1 v1.5\n"
            "  2. happ://crypt2/   RSA-4096, PKCS#1 v1.5\n"
            "  3. happ://crypt3/   RSA-4096, PKCS#1 v1.5\n"
            "  4. happ://crypt4/   RSA-4096, PKCS#1 v1.5\n"
            "  5. happ://crypt5/   RSA-4096 + ChaCha20-Poly1305\n"
            "  6. v2raytun://crypt/  RSA-4096, PKCS#1 v1.5\n"
            "\n"
            "自动解析的包装链接：\n"
            "  happ://add/, v2raytun://import/, incy://add/, incy://import/\n"
            "  以及嵌入在 https URL 中的 happ:// 链接。\n"
            "\n"
            "AES-128-GCM 响应体：使用第 4 项，URL 带 ?key=keyNN。\n"
            "\n"
            "命令行：\n"
            '  python happ_decrypt.py "happ://crypt5/..."\n'
            "  python happ_decrypt.py --file links.txt\n"
            "  python happ_decrypt.py --self-test"
        ),
    },
}

LANGUAGE_NAMES = {"en": "English", "ru": "Русский", "zh": "中文"}
CONFIG_PATH = Path.home() / ".happ_decrypt.json"


class Translator:
    def __init__(self, lang: str):
        self.lang = lang if lang in STRINGS else "en"

    def __call__(self, key: str, **kwargs) -> str:
        template = STRINGS[self.lang].get(key, STRINGS["en"].get(key, key))
        return template.format(**kwargs) if kwargs else template


# ---------------------------------------------------------------------------
# Terminal helpers
# ---------------------------------------------------------------------------

class Palette:
    def __init__(self, enabled: bool):
        self.enabled = enabled

    def _wrap(self, text: str, code: str) -> str:
        if not self.enabled:
            return text
        return f"\033[{code}m{text}\033[0m"

    def title(self, text: str) -> str:
        return self._wrap(text, "1;36")

    def accent(self, text: str) -> str:
        return self._wrap(text, "36")

    def ok(self, text: str) -> str:
        return self._wrap(text, "32")

    def warn(self, text: str) -> str:
        return self._wrap(text, "33")

    def err(self, text: str) -> str:
        return self._wrap(text, "31")

    def dim(self, text: str) -> str:
        return self._wrap(text, "2")


def enable_windows_terminal() -> None:
    if os.name != "nt":
        return
    try:
        import ctypes

        kernel32 = ctypes.windll.kernel32
        for handle_id in (-11, -12):  # stdout, stderr
            handle = kernel32.GetStdHandle(handle_id)
            mode = ctypes.c_uint32()
            if kernel32.GetConsoleMode(handle, ctypes.byref(mode)):
                kernel32.SetConsoleMode(handle, mode.value | 0x0004)
        kernel32.SetConsoleOutputCP(65001)
        kernel32.SetConsoleCP(65001)
    except Exception:  # noqa: BLE001
        pass


def force_utf8_stdio() -> None:
    for stream in (sys.stdout, sys.stderr, sys.stdin):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:  # noqa: BLE001
            pass


# ---------------------------------------------------------------------------
# Language selection / persistence
# ---------------------------------------------------------------------------

def load_saved_language() -> Optional[str]:
    try:
        data = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
        lang = data.get("lang")
        return lang if lang in STRINGS else None
    except Exception:  # noqa: BLE001
        return None


def save_language(lang: str) -> None:
    try:
        CONFIG_PATH.write_text(json.dumps({"lang": lang}), encoding="utf-8")
    except Exception:  # noqa: BLE001
        pass


def choose_language(palette: Palette) -> str:
    print()
    print(palette.title(f"  {APP_NAME}  ·  language / язык / 语言"))
    print()
    print("    1) English")
    print("    2) Русский")
    print("    3) 中文")
    print()
    while True:
        try:
            choice = input("  > ").strip()
        except EOFError:
            return "en"
        mapping = {"1": "en", "2": "ru", "3": "zh", "en": "en", "ru": "ru", "zh": "zh"}
        if choice.lower() in mapping:
            lang = mapping[choice.lower()]
            save_language(lang)
            return lang
        print("  " + "1/2/3")


# ---------------------------------------------------------------------------
# Menu actions
# ---------------------------------------------------------------------------

def _pause(t: Translator) -> None:
    try:
        input("\n" + t("press_enter"))
    except EOFError:
        pass


def action_decrypt(t: Translator, palette: Palette) -> None:
    link = input(t("prompt_link")).strip()
    if not link:
        print(palette.warn(t("cancelled")))
        return
    info = inspect_link(link)
    if info.kind == "plain":
        print(palette.warn(t("not_encrypted")))
        print("  " + info.resolved)
        return
    print(palette.dim(f"{t('detect_mode')}: {info.mode}"))
    try:
        print(palette.ok(t("result")))
        print("  " + decrypt_link(link))
    except HappError as exc:
        print(palette.err(t("error") + " " + str(exc)))


def action_file(t: Translator, palette: Palette) -> None:
    raw = input(t("prompt_file")).strip().strip('"')
    path = Path(raw)
    if not path.exists():
        print(palette.err(t("file_not_found", path=raw)))
        return
    links = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            links.append(line)
    if not links:
        print(palette.warn(t("no_links")))
        return

    ok = fail = 0
    for index, link in enumerate(links, 1):
        try:
            plain = decrypt_link(link)
            ok += 1
            print(f"  [{index}/{len(links)}] {plain}")
        except Exception as exc:  # noqa: BLE001
            fail += 1
            print(palette.err(f"  [{index}/{len(links)}] {exc}"))
    print()
    print(palette.accent(t("decrypted_count", ok=ok, fail=fail)))


def action_fetch(t: Translator, palette: Palette) -> None:
    url = input(t("prompt_url")).strip()
    if not url:
        print(palette.warn(t("cancelled")))
        return
    hwid = input(t("prompt_hwid")).strip() or None
    ua = input(t("prompt_ua")).strip() or "happ"
    print(palette.dim(t("fetching", url=url)))
    try:
        text, encrypted = fetch_subscription(url, hwid=hwid, user_agent=ua)
    except Exception as exc:  # noqa: BLE001
        print(palette.err(t("error") + " " + str(exc)))
        return
    print(palette.ok(t("fetch_ok") if encrypted else t("plain_body")))
    print(text)


def action_inspect(t: Translator, palette: Palette) -> None:
    link = input(t("prompt_link")).strip()
    if not link:
        print(palette.warn(t("cancelled")))
        return
    info = inspect_link(link)
    print()
    print(f"  {t('detect_kind')}:   {info.kind}")
    print(f"  {t('detect_mode')}:   {info.mode or '-'}")
    print(f"  {t('detect_len')}: {info.payload_length}")
    if info.marker:
        print(f"  {t('detect_marker')}: {info.marker}")
    if info.resolved != info.input:
        print(f"  resolved:     {info.resolved}")


def action_selftest(t: Translator, palette: Palette) -> None:
    print(palette.dim(t("selftest_title")))
    vectors = Path(__file__).resolve().parent / "tests" / "vectors.json"
    ok = run_self_test(vectors)
    print()
    if ok:
        print(palette.ok(t("selftest_pass")))
    else:
        print(palette.err(t("selftest_fail")))


def show_help(t: Translator, palette: Palette) -> None:
    print()
    print(palette.accent(t("help")))


def menu_labels(t: Translator) -> list[tuple[str, str]]:
    return [
        ("1", t("m_decrypt")),
        ("2", t("m_exit")),
        ("3", t("m_file")),
        ("4", t("m_fetch")),
        ("5", t("m_inspect")),
        ("6", t("m_selftest")),
        ("7", t("m_lang")),
        ("8", t("m_help")),
    ]


def interactive_menu(lang: str, palette: Palette) -> None:
    while True:
        t = Translator(lang)
        print()
        print(palette.title("=" * 62))
        print(palette.title(f"  {APP_NAME} {APP_VERSION}  ·  {t('tagline')}"))
        print(palette.title("=" * 62))
        for number, label in menu_labels(t):
            print(f"  {palette.accent(number + ')')} {label}")
        print(palette.dim("-" * 62))
        try:
            choice = input("  " + t("prompt_choice")).strip().lower()
        except (EOFError, KeyboardInterrupt):
            print()
            print(t("bye"))
            return

        if not choice:
            continue
        if choice == "1":
            action_decrypt(t, palette)
        elif choice == "2":
            print(t("bye"))
            return
        elif choice == "3":
            action_file(t, palette)
        elif choice == "4":
            action_fetch(t, palette)
        elif choice == "5":
            action_inspect(t, palette)
        elif choice == "6":
            action_selftest(t, palette)
        elif choice == "7":
            lang = choose_language(palette)
            continue
        elif choice in ("8", "h", "help", "?"):
            show_help(t, palette)
        else:
            print(palette.warn(t("invalid_choice")))
        _pause(t)


# ---------------------------------------------------------------------------
# Non-interactive mode
# ---------------------------------------------------------------------------

def run_batch(args, lang: str, palette: Palette) -> int:
    t = Translator(lang)
    links: list[str] = []
    if args.link:
        links.append(args.link)
    if args.file:
        path = Path(args.file)
        if not path.exists():
            print(palette.err(t("file_not_found", path=args.file)), file=sys.stderr)
            return 1
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if line and not line.startswith("#"):
                links.append(line)

    output = []
    failed = 0
    for link in links:
        try:
            if args.fetch:
                text, encrypted = fetch_subscription(link, hwid=args.hwid, user_agent=args.ua)
                output.append(text)
            else:
                output.append(decrypt_link(link))
        except Exception as exc:  # noqa: BLE001
            failed += 1
            output.append({"input": link, "error": str(exc)})

    if args.json:
        print(json.dumps(output, ensure_ascii=False, indent=2))
    else:
        for item in output:
            if isinstance(item, dict):
                print(f"Error: {item['error']}", file=sys.stderr)
            else:
                print(item)
    return 1 if failed else 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="happ_decrypt.py",
        description="Decrypt Happ / v2RayTun subscription links.",
    )
    parser.add_argument("link", nargs="?", help="a happ:// or v2raytun:// link")
    parser.add_argument("-f", "--file", help="file with one link per line")
    parser.add_argument("--fetch", action="store_true",
                        help="fetch a subscription URL and decrypt an AES-GCM body")
    parser.add_argument("--hwid", help="X-HWID header for --fetch")
    parser.add_argument("--ua", default="happ", help="User-Agent for --fetch (default: happ)")
    parser.add_argument("--json", action="store_true", help="emit JSON")
    parser.add_argument("--self-test", action="store_true", help="run the built-in test suite")
    parser.add_argument("--lang", choices=sorted(STRINGS), help="interface language")
    parser.add_argument("--no-color", action="store_true", help="disable ANSI colors")
    parser.add_argument("--version", action="version", version=f"{APP_NAME} {APP_VERSION}")
    return parser


def main(argv: Optional[list[str]] = None) -> int:
    force_utf8_stdio()
    enable_windows_terminal()

    args = build_parser().parse_args(argv)
    use_color = sys.stdout.isatty() and not args.no_color and not os.environ.get("NO_COLOR")
    palette = Palette(use_color)

    if AESGCM is None:
        lang = args.lang or load_saved_language() or "en"
        print(palette.err(Translator(lang)("missing_crypto")))
        return 2

    lang = args.lang or load_saved_language()

    if args.self_test:
        lang = lang or "en"
        vectors = Path(__file__).resolve().parent / "tests" / "vectors.json"
        return 0 if run_self_test(vectors) else 1

    if args.link or args.file:
        return run_batch(args, lang or "en", palette)

    if lang is None:
        lang = choose_language(palette)

    try:
        interactive_menu(lang, palette)
    except KeyboardInterrupt:
        print()
        print(Translator(lang)("bye"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())