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
- Merge several provider subscriptions, deduplicate nodes, prefix them by
  provider, diff changes between refreshes and serve the result from one local
  URL with auto-refresh.
- Generate a QR code and ready-made import links for sing-box, Clash, Hiddify
  and v2rayNG.
- Lint subscriptions for `allowInsecure`, missing TLS, weak Shadowsocks ciphers
  and plain-HTTP subscription URLs.
- One dependency: [`cryptography`](https://pypi.org/project/cryptography/);
  [`qrcode`](https://pypi.org/project/qrcode/) is used for the terminal QR.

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

Press `happ-decrypt.cmd` (or `python happ_decrypt.py`) and you get a full-screen
window with five items:

1. Decrypt a link — paste `happ://...` or `v2raytun://...` and get the URL.
2. Device limit helper — re-host a single subscription with a pinned HWID.
3. Subscriptions — merge, refresh, diff and serve several providers.
4. Share — QR code and import links for the local subscription URL.
5. Security check — flag risky nodes and subscription URLs.

| Key | Action |
|-----|--------|
| 1–5 | Open an item |
| ↑/↓ + Enter | Select an item |
| L | Change language |
| Q | Quit |

It clears the screen and centres a bordered window, so it never appears below
previous output.

The chosen language is remembered in `~/.happ_decrypt.json`; `--lang en|ru|zh`
overrides it for one run.

The Chinese interface needs a console font with CJK glyphs. When Chinese is
selected, the script switches the classic console to Microsoft YaHei / SimSun
automatically. If that is not possible, it shows a short notice and falls back to
English; set the font manually (title bar → Properties → Font) and pick Chinese
again. Windows Terminal already provides its own CJK fallback.

#### Launch troubleshooting

If `py happ_decrypt.py` prints `can't open file ... No such file or directory`,
use `happ-decrypt.cmd` or pass the absolute path:

```bat
python "%CD%\happ_decrypt.py"
```

### Device limit helper

Menu item **2** fetches a subscription with a stable `X-HWID` (generated once and
stored in `~/.happ_decrypt.json`), saves the node list to `subscription.txt` and
can serve it to the rest of your LAN at `http://<local-ip>:<port>/<token>`.

What it actually changes: when your other devices import the local URL, the
provider never sees their subscription requests — only the one made by this
script with the pinned HWID. So **if the provider counts devices by HWID**, all
of them look like a single device.

What it cannot do: create real capacity. The nodes still connect from every
device, so limits on simultaneous connections or distinct IPs are enforced on
the provider side and cannot be bypassed locally.

### Subscription manager (item 3)

Store any number of provider subscriptions in `~/.happ_decrypt.json`:

- **Add** — name, URL and optional HWID; the subscription is fetched once to
  validate it.
- **Remove** — pick by number.
- **List** — provider, host and cached node count.
- **Refresh** — fetches all, drops duplicate nodes (same host/port/key), renames
  the rest as `[Provider] 01`, and prints what changed since the last refresh.
- **Serve** — starts a local HTTP server with the merged list and refreshes it
  every N hours (default 6) while it runs.

The merged list is cached in `~/.happ_decrypt_cache.json`, so a temporary
provider outage does not wipe the last good version, and the diff shows added
and removed nodes after each refresh.

### Share (item 4)

Paste a subscription URL (or press Enter to reuse the last served URL) and get:

- a QR code rendered in the terminal;
- `sing-box://`, `clash://`, `hiddify://` and `v2rayng://` import links.

The QR uses the optional `qrcode` package; the import links work without it.

### Security check (item 5)

Accepts a subscription URL, a `happ://` link or a single node. It reports nodes
with:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- missing TLS for `vless`, `vmess` and `trojan`;
- weak Shadowsocks ciphers (`rc4-md5`, `*-cfb`, `chacha20`, …);
- a plain `http://` subscription URL.

Full node URIs are not printed, so the report is safe to screenshot.

### Two layers of "encrypted subscription"

1. **Deep link encryption** — the whole subscription URL is packed into
   `happ://crypt...`. This is what non-Happ clients cannot read, and what the
   decryptor is mainly for.
2. **Response body encryption** — the URL is normal, but it carries `?key=keyNN`
   and the server returns an AES-128-GCM body with the tag in the
   `Encrypt-Tag` header (fixed IV `kkkkkkkkkkkk`). Use `--fetch` for that.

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
requirements.txt     cryptography, qrcode
README.md
LICENSE
```

Runtime files (created automatically):

- `~/.happ_decrypt.json` — language, HWID, saved subscriptions;
- `~/.happ_decrypt_cache.json` — merged subscription cache and last diff;
- `subscription.txt` — node list written by the device helper.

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

Нужен Python 3.9+. Зависимости — `cryptography` и `qrcode` (для QR в терминале).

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

Запусти `happ-decrypt.cmd` (или `python happ_decrypt.py`) — откроется
полноэкранное окно с пятью пунктами:

1. Расшифровать ссылку — вставь `happ://...` или `v2raytun://...`.
2. Лимит устройств — локальная раздача одной подписки с закреплённым HWID.
3. Подписки — объединение, обновление, diff и раздача нескольких провайдеров.
4. Поделиться — QR-код и ссылки импорта для локального URL.
5. Проверка безопасности — подозрительные узлы и URL подписки.

| Клавиша | Действие |
|---------|----------|
| 1–5 | Открыть пункт |
| ↑/↓ + Enter | Выбрать пункт |
| L | Сменить язык |
| Q | Выход |

Выбранный язык сохраняется в `~/.happ_decrypt.json`; флаг `--lang en|ru|zh`
переопределяет его на один запуск.

### Лимит устройств

Пункт **2** скачивает подписку с постоянным `X-HWID` (генерируется один раз и
хранится в `~/.happ_decrypt.json`), сохраняет список серверов в
`subscription.txt` и может раздать его остальной локальной сети по адресу
`http://<local-ip>:<port>/<token>`.

Что это реально меняет: когда остальные устройства берут подписку по локальному
URL, провайдер не видит их запросов — только один запрос от скрипта с
закреплённым HWID. То есть **если провайдер считает устройства по HWID**, все
они выглядят как одно устройство.

Чего это не делает: не создаёт дополнительную ёмкость. Серверы по-прежнему
подключаются с каждого устройства, поэтому лимиты по одновременным
подключениям или по разным IP проверяются на стороне провайдера и локально не
обходятся.

### Менеджер подписок (пункт 3)

Список провайдеров хранится в `~/.happ_decrypt.json`:

- **Добавить** — имя, URL и при желании HWID; подписка сразу проверяется.
- **Удалить** — по номеру.
- **Список** — провайдер, хост и число узлов в кэше.
- **Обновить** — скачивает все, убирает дубликаты (тот же host/port/ключ),
  переименовывает остальные в `[Провайдер] 01` и показывает, что изменилось.
- **Раздать** — поднимает локальный HTTP-сервер с объединённым списком и
  обновляет его каждые N часов (по умолчанию 6).

Объединённый список кэшируется в `~/.happ_decrypt_cache.json`, поэтому
временная недоступность провайдера не затирает последнюю рабочую версию.

### Поделиться (пункт 4)

Вставь URL подписки (или нажми Enter, чтобы взять последний разданный) и получи:

- QR-код прямо в терминале;
- ссылки импорта `sing-box://`, `clash://`, `hiddify://`, `v2rayng://`.

QR использует пакет `qrcode`; ссылки импорта работают и без него.

### Проверка безопасности (пункт 5)

Принимает URL подписки, ссылку `happ://` или один узел. Показывает узлы с:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- отсутствием TLS для `vless`, `vmess`, `trojan`;
- слабыми шифрами Shadowsocks (`rc4-md5`, `*-cfb`, `chacha20`, …);
- подпиской по обычному `http://`.

Полные URI не печатаются, так что отчёт можно спокойно скриншотить.

### Два уровня шифрования

1. **Deep-link** — вся ссылка упакована в `happ://crypt...` (пять поколений,
   включая `crypt5` с RSA-4096 + ChaCha20-Poly1305).
2. **Тело подписки** — обычный URL с `?key=keyNN`, сервер отдаёт AES-128-GCM
   тело и тег в заголовке `Encrypt-Tag`. Для этого используй `--fetch`.

### Поддерживаемые форматы

`happ://crypt/` (RSA-1024), `crypt2/3/4` (RSA-4096, PKCS#1 v1.5),
`crypt5` (RSA-4096 + ChaCha20-Poly1305, salted и legacy),
`v2raytun://crypt/` (RSA-4096). Обёртки `happ://add/`, `v2raytun://import/`,
`incy://add|import/` и ссылки внутри `https://` разворачиваются автоматически.

### Файлы и тесты

```
happ_decrypt.py      весь инструмент (логика, ключи, тест-векторы)
happ-decrypt.cmd     запуск в Windows (абсолютный путь)
requirements.txt     cryptography, qrcode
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

需要 Python 3.9+,依赖 `cryptography` 和 `qrcode`(终端二维码)。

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

运行 `happ-decrypt.cmd`(或 `python happ_decrypt.py`),会打开一个有五个选项的
全屏窗口:

1. 解密链接 — 粘贴 `happ://...` 或 `v2raytun://...`。
2. 设备限制助手 — 用固定 HWID 本地转发单个订阅。
3. 订阅管理 — 合并、刷新、差异、转发多个服务商。
4. 分享 — 本地 URL 的二维码和导入链接。
5. 安全检查 — 有风险的节点和订阅 URL。

| 按键 | 功能 |
|------|------|
| 1–5 | 打开项目 |
| ↑/↓ + Enter | 选择项目 |
| L | 切换语言 |
| Q | 退出 |

语言选择保存在 `~/.happ_decrypt.json`，`--lang en|ru|zh` 可临时覆盖。

### 设备限制助手

菜单第 **2** 项会用固定的 `X-HWID`(首次生成后保存在 `~/.happ_decrypt.json`)
获取订阅,把节点列表保存到 `subscription.txt`,并可通过
`http://<local-ip>:<port>/<token>` 分享给局域网内的其他设备。

实际改变的是:其他设备从本地 URL 导入订阅时,服务商看不到它们的订阅请求,
只会看到脚本这一次带固定 HWID 的请求。因此**如果服务商按 HWID 统计设备**,
所有设备看起来就是同一台。

它做不到的:增加真实容量。节点仍然从每台设备直接连接,所以并发连接数或
不同 IP 的限制由服务商侧执行,无法在本地绕过。

### 订阅管理(第 3 项)

服务商列表保存在 `~/.happ_decrypt.json`:

- **添加** — 名称、URL 和可选的 HWID;会先拉取一次验证。
- **删除** — 按编号。
- **列表** — 服务商、主机和缓存的节点数。
- **刷新** — 拉取全部,去掉重复节点(相同 host/port/密钥),其余重命名为
  `[服务商] 01`,并显示自上次刷新以来的变化。
- **转发** — 启动本地 HTTP 服务器提供合并后的列表,并每 N 小时自动刷新
  (默认 6)。

合并结果缓存到 `~/.happ_decrypt_cache.json`,服务商暂时不可用也不会覆盖
上一次可用的版本。

### 分享(第 4 项)

粘贴订阅 URL(或按 Enter 使用上次转发的 URL),即可得到:

- 终端里的二维码;
- `sing-box://`、`clash://`、`hiddify://`、`v2rayng://` 导入链接。

二维码需要 `qrcode` 包;导入链接不需要它。

### 安全检查(第 5 项)

接受订阅 URL、`happ://` 链接或单个节点,标出:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- `vless`、`vmess`、`trojan` 缺少 TLS;
- 弱 Shadowsocks 加密(`rc4-md5`、`*-cfb`、`chacha20` 等);
- 使用普通 `http://` 的订阅地址。

完整 URI 不会打印,报告可以直接截图。

### 两层加密

1. **深链接**：整条订阅 URL 封装在 `happ://crypt...` 中（共五代，`crypt5`
   使用 RSA-4096 + ChaCha20-Poly1305，包含 salted 与 legacy 两种布局）。
2. **响应体**：普通 URL 带 `?key=keyNN`，服务器返回 AES-128-GCM 响应体，
   认证标签放在 `Encrypt-Tag` 头中。使用 `--fetch` 获取。

### 支持格式

`happ://crypt/`（RSA-1024）、`crypt2/3/4`（RSA-4096，PKCS#1 v1.5）、
`crypt5`（RSA-4096 + ChaCha20-Poly1305）、`v2raytun://crypt/`（RSA-4096）。
`happ://add/`、`v2raytun://import/`、`incy://add|import/` 以及嵌入在
`https://` 中的链接会自动展开。

### 文件与测试

```
happ_decrypt.py      全部功能（逻辑、密钥、测试向量）
happ-decrypt.cmd     Windows 启动器（绝对路径）
requirements.txt     cryptography, qrcode
README.md
LICENSE
```

```bash
python happ_decrypt.py --self-test   # 26 项检查
```

### 许可证

MIT，见 `LICENSE`。
