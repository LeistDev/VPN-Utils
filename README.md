# VPN-Utils — HappDecrypt

Decrypt **Happ** and **v2RayTun** subscription links and turn them back into a
normal `https://…` subscription URL that any client (Karing, sing-box, v2rayN,
NekoBox, …) can read.

**English** · [Русский](#русский) · [中文](#中文)

```
happ://crypt5/neirJDWaFpKE...   ->   https://vpn.example/api/v1/client/subscribe?token=...
```

The project is a single Python file: the key tables and the regression vectors
are embedded, so there is nothing else to install or copy besides one dependency.

---

## English

### Features

- All five `happ://crypt*` generations and `v2raytun://crypt/`.
- Both `crypt5` layouts: the new salted+XOR layout and the legacy one.
- Resolves `happ://add/`, `v2raytun://import/`, `incy://add|import/` and links
  embedded inside an `https://` URL.
- Fetches subscriptions over HTTP and decrypts the **AES-128-GCM** response
  body (`?key=keyNN` + `Encrypt-Tag` header).
- Interactive menu, one-shot command line, JSON output and a built-in test suite.
- Interface in **English**, **Russian** and **Chinese**.
- One dependency: [`cryptography`](https://pypi.org/project/cryptography/).

### Install

```bash
python -m pip install -r requirements.txt
```

Python 3.9+ is enough.

### Run

On Windows the simplest way is to start the launcher (it uses an absolute path,
so it works regardless of the current directory):

```bat
happ-decrypt.cmd
```

Or run the script directly:

```bash
# interactive menu (asks for a language on first run)
python happ_decrypt.py

# one link
python happ_decrypt.py "happ://crypt5/..."

# a file with one link per line (# comments allowed)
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

### Menu

The menu is a full-screen console UI: it clears the screen, centres a bordered
window, and supports **arrow keys + Enter**, direct number keys (`1`–`8`) and
`Q` to quit. It never appends itself below previous output, so nothing has to be
scrolled.

| # | Action |
|---|--------|
| 1 | Decrypt a link |
| 2 | Exit |
| 3 | Decrypt links from a file |
| 4 | Fetch an encrypted subscription over HTTP |
| 5 | Inspect a link without decrypting |
| 6 | Run self-test |
| 7 | Change language |
| 8 | Help and supported formats |

The chosen language is remembered in `~/.happ_decrypt.json`; `--lang en|ru|zh`
overrides it for one run.

If Chinese characters appear as boxes, the script tries to switch the classic
console to Microsoft YaHei / SimSun automatically. If the font is not installed,
change the console font manually (right-click the window title → Properties →
Font).

#### Launch troubleshooting

If `py happ_decrypt.py` prints `can't open file ... No such file or directory`,
use `happ-decrypt.cmd` or pass the absolute path:

```bat
python "%CD%\happ_decrypt.py"
```

### Two layers of "encrypted subscription"

1. **Deep link encryption** — the whole subscription URL is packed into
   `happ://crypt...`. This is what non-Happ clients cannot read, and what the
   decryptor is mainly for.
2. **Response body encryption** — the URL is normal, but it carries `?key=keyNN`
   and the server returns an AES-128-GCM body with the tag in the
   `Encrypt-Tag` header (fixed IV `kkkkkkkkkkkk`). Use menu item 4 or `--fetch`.

### Supported formats

| Format | Scheme | Cryptography |
|---|---|---|
| `crypt`  | `happ://crypt/...`  | RSA-1024, PKCS#1 v1.5, 128-byte blocks |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, 512-byte blocks |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 (salted and legacy layouts) |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, one block |

### How `crypt5` works

```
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

### Files

```
happ_decrypt.py      the whole tool (logic, keys, test vectors)
happ-decrypt.cmd     optional Windows launcher (absolute path, no PATH issues)
requirements.txt     cryptography
README.md
LICENSE
```

### Self-test

`--self-test` runs 26 checks: NIST AES-128-GCM vectors, the RFC 8439
ChaCha20-Poly1305 vector, and 23 end-to-end links (every format, both `crypt5`
layouts, plus long multi-block URLs). The reference links were generated with
the `hpwnr` project's binary and are decrypted independently here.

```bash
python happ_decrypt.py --self-test
```

### Key tables

The RSA and AES keys are embedded in the `Key material` section of
`happ_decrypt.py`. They are public — they live inside the Happ/v2RayTun clients
and are published by `hpwnr`. An unknown `crypt5` marker means the table no
longer matches the current app version; replace that section with a fresh table
in that case.

### Notes

- Use it only with subscriptions you are entitled to access.
- The tool does not bypass provider authentication; it only decodes links you
  already have.

### License

MIT — see `LICENSE`.

---

## Русский

### Что это

Дешифратор подписок **Happ** и **v2RayTun**: превращает ссылку
`happ://crypt...` обратно в обычный URL подписки, который понимают Karing,
sing-box, v2rayN, NekoBox и другие клиенты.

Весь инструмент — один файл `happ_decrypt.py`: таблицы ключей и тест-векторы
встроены, поэтому больше ничего копировать не нужно.

### Установка

```bash
python -m pip install -r requirements.txt
```

Нужен Python 3.9+. Единственная зависимость — `cryptography`.

### Запуск

В Windows проще всего запустить `happ-decrypt.cmd` — он подставляет абсолютный
путь и не зависит от текущего каталога.

```bash
# интерактивное меню (при первом запуске спросит язык)
python happ_decrypt.py

# одна ссылка
python happ_decrypt.py "happ://crypt5/..."

# файл, по одной ссылке в строке
python happ_decrypt.py --file links.txt

# скачать подписку и снять AES-GCM
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234 --ua happ

# одна ссылка в одну команду: расшифровать и сразу скачать
python happ_decrypt.py "happ://crypt5/..." --fetch

# JSON
python happ_decrypt.py "happ://crypt4/..." --json

# тесты
python happ_decrypt.py --self-test
```

### Меню

Меню полноэкранное: очищает консоль, рисует рамку по центру, управляется
**стрелками + Enter**, цифрами `1`–`8` и `Q` для выхода.

| # | Действие |
|---|----------|
| 1 | Расшифровать ссылку |
| 2 | Выход |
| 3 | Расшифровать ссылки из файла |
| 4 | Скачать зашифрованную подписку по HTTP |
| 5 | Показать информацию о ссылке (без расшифровки) |
| 6 | Запустить самопроверку |
| 7 | Сменить язык |
| 8 | Справка и форматы |

Выбранный язык сохраняется в `~/.happ_decrypt.json`; флаг `--lang en|ru|zh`
переопределяет его на один запуск.

### Два уровня шифрования

1. **Deep-link** — вся ссылка упакована в `happ://crypt...` (пять поколений,
   включая `crypt5` с RSA-4096 + ChaCha20-Poly1305).
2. **Тело подписки** — обычный URL с `?key=keyNN`, сервер отдаёт AES-128-GCM
   тело и тег в заголовке `Encrypt-Tag`. Это пункт меню 4 или `--fetch`.

### Поддерживаемые форматы

`happ://crypt/` (RSA-1024), `crypt2/3/4` (RSA-4096, PKCS#1 v1.5),
`crypt5` (RSA-4096 + ChaCha20-Poly1305, salted и legacy),
`v2raytun://crypt/` (RSA-4096). Обёртки `happ://add/`, `v2raytun://import/`,
`incy://add|import/` и ссылки внутри `https://` разворачиваются автоматически.

### Файлы и тесты

```
happ_decrypt.py      весь инструмент (логика, ключи, тест-векторы)
happ-decrypt.cmd     запуск в Windows (абсолютный путь)
requirements.txt     cryptography
README.md
LICENSE
```

```bash
python happ_decrypt.py --self-test   # 26 проверок
```

### Лицензия

MIT — см. `LICENSE`.

---

## 中文

### 这是什么

**Happ / v2RayTun** 订阅链接解密器：把 `happ://crypt...` 链接还原成普通的
订阅 URL，Karing、sing-box、v2rayN、NekoBox 等客户端都能直接使用。

整个工具就是一个 `happ_decrypt.py`：密钥表和测试向量都已内嵌，无需其他文件。

### 安装

```bash
python -m pip install -r requirements.txt
```

需要 Python 3.9+，唯一依赖是 `cryptography`。

### 运行

Windows 下最简单的启动方式是 `happ-decrypt.cmd`（使用绝对路径，不受当前目录影响）。

```bash
# 交互式菜单（首次运行会选择语言）
python happ_decrypt.py

# 单条链接
python happ_decrypt.py "happ://crypt5/..."

# 文件，每行一条链接
python happ_decrypt.py --file links.txt

# 获取订阅并解密 AES-GCM 响应体
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234 --ua happ

# 也可以直接传入加密链接，先解密再下载
python happ_decrypt.py "happ://crypt5/..." --fetch

# JSON 输出
python happ_decrypt.py "happ://crypt4/..." --json

# 测试
python happ_decrypt.py --self-test
```

### 菜单

菜单是全屏界面：清屏、居中显示带边框的窗口，支持**方向键 + Enter**、
数字 `1`–`8` 和 `Q` 退出。

| # | 功能 |
|---|------|
| 1 | 解密一条链接 |
| 2 | 退出 |
| 3 | 从文件解密多条链接 |
| 4 | 通过 HTTP 获取加密订阅 |
| 5 | 查看链接信息（不解密） |
| 6 | 运行自检 |
| 7 | 切换语言 |
| 8 | 帮助和支持的格式 |

语言选择保存在 `~/.happ_decrypt.json`，`--lang en|ru|zh` 可临时覆盖。

### 两层加密

1. **深链接**：整条订阅 URL 封装在 `happ://crypt...` 中（共五代，`crypt5`
   使用 RSA-4096 + ChaCha20-Poly1305，包含 salted 与 legacy 两种布局）。
2. **响应体**：普通 URL 带 `?key=keyNN`，服务器返回 AES-128-GCM 响应体，
   认证标签放在 `Encrypt-Tag` 头中。使用菜单第 4 项或 `--fetch`。

### 支持格式

`happ://crypt/`（RSA-1024）、`crypt2/3/4`（RSA-4096，PKCS#1 v1.5）、
`crypt5`（RSA-4096 + ChaCha20-Poly1305）、`v2raytun://crypt/`（RSA-4096）。
`happ://add/`、`v2raytun://import/`、`incy://add|import/` 以及嵌入在
`https://` 中的链接会自动展开。

### 文件与测试

```
happ_decrypt.py      全部功能（逻辑、密钥、测试向量）
happ-decrypt.cmd     Windows 启动器（绝对路径）
requirements.txt     cryptography
README.md
LICENSE
```

```bash
python happ_decrypt.py --self-test   # 26 项检查
```

### 许可证

MIT，见 `LICENSE`。