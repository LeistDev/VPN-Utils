# VPN-Utils / HappDecrypt

**Decrypt Happ and v2RayTun subscription links into normal `https://` URLs.**

**English** · [Русский](README.ru.md) · [中文](README.zh.md)

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

![HappDecrypt main menu](images/menu.png)

One Python file with embedded keys and test vectors. Only two pip dependencies.

## Quick start

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

On Windows, double-click `happ-decrypt.cmd` instead. Python 3.9 or newer.

Already have a link? Decrypt it in one command:

```bash
python happ_decrypt.py "happ://crypt5/..."
```

## What you get

- Every `happ://crypt*` generation, `v2raytun://crypt/` and their common wrappers.
- One link, a file of links, or an HTTP subscription with an AES-128-GCM body.
- A subscription manager: merge providers, deduplicate nodes, diff refreshes, serve one local URL.
- QR codes and import links for sing-box, Clash, Hiddify and v2rayNG.
- A security check for `allowInsecure`, missing TLS, weak Shadowsocks ciphers and plain HTTP.
- A polished terminal UI in English, Russian and Chinese.

## Screenshots

**Decrypt a link**

![Decrypt a link](images/decrypt.png)

**Subscriptions**

![Subscriptions](images/subscriptions.png)

**Security check**

![Security check](images/security.png)

## Menu

| # | Item | What it does |
|---|---|---|
| 1 | Decrypt a link | Paste `happ://...` or `v2raytun://...` and get the original URL |
| 2 | Device limit helper | Re-host one subscription with a pinned HWID |
| 3 | Subscriptions | Add, remove, list, refresh and serve providers |
| 4 | Share | QR code and import links for a subscription URL |
| 5 | Security check | Flag risky nodes and subscription URLs |

| Key | Action |
|---|---|
| `1` to `5` | Open a menu item |
| `↑` / `↓`, `j` / `k` | Move the selection |
| `Home` / `End`, `PgUp` / `PgDn` | First, last or next page |
| `Enter` | Open the selected item |
| `L` | Change the language |
| `Q` / `Esc` | Quit |

The interface remembers your language in `~/.happ_decrypt.json`.

## Command line

| Flag | Description |
|---|---|
| `LINK` | One `happ://` or `v2raytun://` link |
| `-f`, `--file PATH` | Read one link per line (`#` comments allowed) |
| `--fetch` | Fetch the subscription and decrypt the AES-GCM body |
| `--hwid ID` | `X-HWID` header for `--fetch` |
| `--ua NAME` | `User-Agent` for `--fetch` (default `happ`) |
| `--json` | Emit JSON |
| `--lang en\|ru\|zh` | Interface language for this run |
| `--no-color` | Disable ANSI colors |
| `--self-test` | Run the built-in tests |
| `--version` | Print the version |

```bash
# interactive menu
python happ_decrypt.py

# one link
python happ_decrypt.py "happ://crypt5/..."

# a file with one link per line
python happ_decrypt.py --file links.txt

# fetch a subscription and strip the AES-GCM layer
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234

# JSON for scripts
python happ_decrypt.py "happ://crypt4/..." --json
```

## Device limit helper

Menu item **2** fetches a subscription with a stable `X-HWID`, saves the nodes to `subscription.txt` and can serve them to your LAN. It helps when a provider counts devices by HWID. It cannot bypass limits on simultaneous connections or distinct IPs.

## Subscription manager

Menu item **3** stores any number of providers in `~/.happ_decrypt.json`:

- **Add**: name, URL and optional HWID. The subscription is validated once.
- **Remove**: pick an entry by number.
- **List**: provider, host and cached node count.
- **Refresh**: drop duplicate nodes, rename the rest as `[Provider] 01` and show what changed.
- **Serve**: start a local HTTP server and refresh it every N hours (default 6).

The merged list is cached in `~/.happ_decrypt_cache.json`, so a temporary outage does not wipe the last good version.

## Share and security

**Share** (item 4) renders a terminal QR code and `sing-box://`, `clash://`, `hiddify://` and `v2rayng://` import links.

**Security check** (item 5) accepts a subscription URL, a `happ://` link or a single node and flags `allowInsecure`, missing TLS, weak Shadowsocks ciphers and plain `http://` URLs. Full node URIs are never printed.

## Technical details

<details>
<summary>Supported formats</summary>

| Format | Scheme | Cryptography |
|---|---|---|
| `crypt` | `happ://crypt/...` | RSA-1024, PKCS#1 v1.5, 128-byte blocks |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, 512-byte blocks |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, one block |

</details>

<details>
<summary>Two encryption layers</summary>

1. **Deep link**: the whole subscription URL is packed into `happ://crypt...`.
2. **Response body**: a normal URL with `?key=keyNN` returns an AES-128-GCM body with the tag in the `Encrypt-Tag` header. Use `--fetch` for that.

</details>

<details>
<summary>How crypt5 works</summary>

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

</details>

<details>
<summary>Files and runtime data</summary>

| File | Purpose |
|---|---|
| `happ_decrypt.py` | The whole tool (logic, keys, test vectors) |
| `happ-decrypt.cmd` | Optional Windows launcher |
| `requirements.txt` | `cryptography`, `qrcode` |
| `images/` | Screenshots used in this README |

Runtime files, created automatically:

| File | Contents |
|---|---|
| `~/.happ_decrypt.json` | Language, HWID and saved subscriptions |
| `~/.happ_decrypt_cache.json` | Merged subscription cache and last diff |
| `subscription.txt` | Node list written by the device helper |

</details>

<details>
<summary>Self-test and key tables</summary>

`--self-test` runs 26 checks: NIST AES-128-GCM vectors, the RFC 8439 ChaCha20-Poly1305 vector and 23 end-to-end links.

```bash
python happ_decrypt.py --self-test
```

The RSA and AES keys are embedded in the `Key material` section of `happ_decrypt.py`. They are public: they live inside the Happ and v2RayTun clients and are published by `hpwnr`. If a new `crypt5` marker appears, replace that section with a fresh key table.

</details>

## Notes

- Use it only with subscriptions you are entitled to access.
- The tool does not bypass provider authentication. It only decodes links you already have.

## License

MIT. See `LICENSE`.
