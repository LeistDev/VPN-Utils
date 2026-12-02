# VPN-Utils / HappDecrypt

**Decrypt Happ and v2RayTun subscription links into normal `https://` URLs.**

**English** · [Русский](README.ru.md) · [中文](README.zh.md)

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

```text
happ://crypt5/neirJDWaFpKE...   ->   https://vpn.example/api/v1/client/subscribe?token=...
```

One Python file. The key tables and test vectors are embedded, so you only need the script and its two pip dependencies.

---

## Why HappDecrypt

Happ and v2RayTun hide the real subscription URL inside an encrypted
`happ://crypt...` link. Most clients cannot read that link, but a normal
`https://` subscription URL works everywhere: Karing, sing-box, v2rayN,
NekoBox, Clash, Hiddify and more.

HappDecrypt turns the encrypted link back into the original URL, and can also
strip the AES-128-GCM layer that some providers put on the response body.

## Highlights

| Area | What you get |
|---|---|
| Formats | All five `happ://crypt*` generations and `v2raytun://crypt/` |
| Wrappers | `happ://add/`, `v2raytun://import/`, `incy://add\|import/` and links inside `https://` URLs |
| Fetch | HTTP download with AES-128-GCM response decryption |
| Interface | Full-screen terminal UI in English, Russian and Chinese |
| Subscriptions | Merge providers, deduplicate nodes, diff refreshes, serve one local URL |
| Sharing | Terminal QR code and import links for sing-box, Clash, Hiddify and v2rayNG |
| Security | Lint for `allowInsecure`, missing TLS, weak Shadowsocks ciphers and plain HTTP |
| Automation | One-shot command line, file mode and JSON output |
| Tests | Built-in suite with 26 checks |

## Quick start

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

On Windows you can also double-click the launcher. It uses an absolute path, so
it works from any directory:

```bat
happ-decrypt.cmd
```

Python 3.9 or newer is enough.

## Interactive interface

The script opens a full-screen app in the alternate screen buffer, so old frames
never pile up in your scrollback. The main menu looks like this:

```text
╭─ HappDecrypt ───────────────────────────────────────────────────╮
│  v1.4.0   ·   Happ / v2RayTun subscription decryptor            │
├─────────────────────────────────────────────────────────────────┤
│ ▸ 01   Decrypt a link                                           │
│ ◇ 02   Device limit helper (re-host subscription)               │
│ ▫ 03   Subscriptions (merge, refresh, diff, serve)              │
│ ► 04   Share: QR code and import links                          │
│ ■ 05   Security check                                           │
├─────────────────────────────────────────────────────────────────┤
│ ↑/↓ select   ·   Enter open   ·   L language   ·   Esc / Q quit │
╰─────────────────────────────────────────────────────────────────╯
```

Design details:

- Semantic color theme with 24-bit true color, 256-color and 16-color fallbacks.
- Gradient wordmark, highlighted selection bar and inline key hints.
- Bordered input field with a custom caret and horizontal scrolling.
- Result cards with automatic wrapping for long URLs.
- Busy spinner while network requests run.
- Responsive layout: it stays aligned from tiny terminals to wide ones.
- `--no-color` and `NO_COLOR` disable all color and keep the layout readable.

### Menu keys

| Key | Action |
|---|---|
| `1` to `5` | Open a menu item |
| `↑` / `↓` or `j` / `k` | Move the selection |
| `Home` / `End` | Jump to the first or last item |
| `PgUp` / `PgDn` | Move by one page |
| `Enter` | Open the selected item |
| `L` | Change the interface language |
| `Q` or `Esc` | Quit |

### Input field keys

| Key | Action |
|---|---|
| `Enter` | Confirm the value |
| `Esc` | Cancel |
| `←` / `→` | Move the caret |
| `Home` / `End` | Jump to the start or end |
| `Backspace` | Delete the character before the caret |
| `Delete` | Delete the character after the caret |

Long links scroll horizontally inside the field, so the caret never leaves the
visible area. The input hint is localized together with the rest of the UI.

## Menu guide

| # | Item | What it does |
|---|---|---|
| 1 | Decrypt a link | Paste `happ://...` or `v2raytun://...` and get the original URL |
| 2 | Device limit helper | Re-host one subscription with a pinned HWID |
| 3 | Subscriptions | Add, remove, list, refresh and serve several providers |
| 4 | Share | QR code and import links for a subscription URL |
| 5 | Security check | Flag risky nodes and subscription URLs |

The chosen language is remembered in `~/.happ_decrypt.json`. The flag
`--lang en|ru|zh` overrides it for one run.

The Chinese interface needs a console font with CJK glyphs. When Chinese is
selected, the script switches the classic console to Microsoft YaHei or SimSun
automatically. If that is not possible, it shows a short notice and falls back
to English. You can also set the font manually in the console properties
(title bar > Properties > Font) and pick Chinese again. Windows Terminal already
provides its own CJK fallback.

## Command line

| Flag | Description |
|---|---|
| `LINK` | One `happ://` or `v2raytun://` link |
| `-f`, `--file PATH` | Read one link per line (`#` comments allowed) |
| `--fetch` | Fetch the subscription and decrypt the AES-GCM body |
| `--hwid ID` | `X-HWID` header for `--fetch` |
| `--ua NAME` | `User-Agent` for `--fetch` (default: `happ`) |
| `--json` | Emit JSON instead of plain text |
| `--lang en\|ru\|zh` | Interface language for this run |
| `--no-color` | Disable ANSI colors |
| `--self-test` | Run the built-in test suite |
| `--version` | Print the version |

Examples:

```bash
# interactive menu
python happ_decrypt.py

# one link
python happ_decrypt.py "happ://crypt5/..."

# a file with one link per line
python happ_decrypt.py --file links.txt

# fetch a subscription and strip the AES-GCM layer
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234 --ua happ

# --fetch also accepts an encrypted link and decrypts it before requesting
python happ_decrypt.py "happ://crypt5/..." --fetch

# JSON for scripts
python happ_decrypt.py "happ://crypt4/..." --json

# tests
python happ_decrypt.py --self-test
```

## Device limit helper

Menu item **2** fetches a subscription with a stable `X-HWID` (generated once
and stored in `~/.happ_decrypt.json`), saves the node list to `subscription.txt`
and can serve it to the rest of your LAN at
`http://<local-ip>:<port>/<token>`.

What it actually changes: when your other devices import the local URL, the
provider never sees their subscription requests, only the one made by this
script with the pinned HWID. So **if the provider counts devices by HWID**, all
of them look like a single device.

What it cannot do: create real capacity. The nodes still connect from every
device, so limits on simultaneous connections or distinct IPs are enforced on
the provider side and cannot be bypassed locally.

## Subscription manager

Store any number of provider subscriptions in `~/.happ_decrypt.json`:

- **Add**: name, URL and optional HWID. The subscription is fetched once to
  validate it.
- **Remove**: pick an entry by number.
- **List**: provider, host and cached node count.
- **Refresh**: fetch all providers, drop duplicate nodes (same host, port and
  key), rename the rest as `[Provider] 01`, and show what changed since the last
  refresh.
- **Serve**: start a local HTTP server with the merged list and refresh it every
  N hours (default 6) while it runs.

The merged list is cached in `~/.happ_decrypt_cache.json`, so a temporary
provider outage does not wipe the last good version, and the diff shows added
and removed nodes after each refresh.

## Share

Paste a subscription URL (or press Enter to reuse the last served URL) and get:

- a QR code rendered in the terminal;
- `sing-box://`, `clash://`, `hiddify://` and `v2rayng://` import links.

The QR uses the optional `qrcode` package. The import links work without it.

## Security check

Accepts a subscription URL, a `happ://` link or a single node. It reports nodes
with:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- missing TLS for `vless`, `vmess` and `trojan`;
- weak Shadowsocks ciphers (`rc4-md5`, `*-cfb`, `chacha20`, ...);
- a plain `http://` subscription URL.

Full node URIs are not printed, so the report is safe to screenshot.

## Two layers of encrypted subscription

1. **Deep link encryption**: the whole subscription URL is packed into
   `happ://crypt...`. This is what non-Happ clients cannot read, and what the
   decryptor is mainly for.
2. **Response body encryption**: the URL is normal, but it carries `?key=keyNN`
   and the server returns an AES-128-GCM body with the tag in the
   `Encrypt-Tag` header (fixed IV `kkkkkkkkkkkk`). Use `--fetch` for that.

## Supported formats

| Format | Scheme | Cryptography |
|---|---|---|
| `crypt` | `happ://crypt/...` | RSA-1024, PKCS#1 v1.5, 128-byte blocks |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, 512-byte blocks |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 (salted and legacy layouts) |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, one block |

## How crypt5 works

```text
payload
  ├─ block-pair swap: ABCD -> CDAB in every 4-character block (self-inverse)
  ├─ marker = first 4 + last 4 characters  -> selects one of 36 RSA keys
  ├─ body   = everything between them
  │    nonce = body[0..12]
  │    salted: 2-char tag + 8-char salt at body[12..22]
  │    length = ASCII digits, then ':'
  │    url    = base64(ChaCha20-Poly1305 ciphertext || tag)
  │    rsa    = base64(RSA ciphertext)
  │
  ├─ RSA-PKCS#1 v1.5 decrypt
  ├─ swap adjacent byte pairs, base64 decode -> 32-byte ChaCha20 key
  │    (salted layout: XOR with the 8-byte salt)
  ├─ ChaCha20-Poly1305 open
  ├─ swap adjacent byte pairs, base64 decode -> the original URL
```

## Files

| File | Purpose |
|---|---|
| `happ_decrypt.py` | The whole tool (logic, keys, test vectors) |
| `happ-decrypt.cmd` | Optional Windows launcher with an absolute path |
| `requirements.txt` | `cryptography`, `qrcode` |
| `README.md` | This document |
| `LICENSE` | MIT license |

Runtime files, created automatically:

| File | Contents |
|---|---|
| `~/.happ_decrypt.json` | Language, HWID and saved subscriptions |
| `~/.happ_decrypt_cache.json` | Merged subscription cache and last diff |
| `subscription.txt` | Node list written by the device helper |

## Self-test

`--self-test` runs 26 checks: NIST AES-128-GCM vectors, the RFC 8439
ChaCha20-Poly1305 vector, and 23 end-to-end links (every format, both `crypt5`
layouts, plus long multi-block URLs). The reference links were generated with
the `hpwnr` project's binary and are decrypted independently here.

```bash
python happ_decrypt.py --self-test
```

## Key tables

The RSA and AES keys are embedded in the `Key material` section of
`happ_decrypt.py`. They are public: they live inside the Happ and v2RayTun
clients and are published by `hpwnr`. An unknown `crypt5` marker means the table
no longer matches the current app version. In that case, replace that section
with a fresh table.

## Notes

- Use it only with subscriptions you are entitled to access.
- The tool does not bypass provider authentication. It only decodes links you
  already have.

## License

MIT. See `LICENSE`.
