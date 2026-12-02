# VPN-Utils / HappDecrypt

**Decrypt Happ and v2RayTun subscription links into normal `https://` URLs.**

[English](#english) · [Русский](#русский) · [中文](#中文)

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

```text
happ://crypt5/neirJDWaFpKE...   ->   https://vpn.example/api/v1/client/subscribe?token=...
```

One Python file. The key tables and test vectors are embedded, so you only need
the script and its two pip dependencies.

---

## English

### Why HappDecrypt

Happ and v2RayTun hide the real subscription URL inside an encrypted
`happ://crypt...` link. Most clients cannot read that link, but a normal
`https://` subscription URL works everywhere: Karing, sing-box, v2rayN,
NekoBox, Clash, Hiddify and more.

HappDecrypt turns the encrypted link back into the original URL, and can also
strip the AES-128-GCM layer that some providers put on the response body.

### Highlights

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

### Quick start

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

### Interactive interface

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

#### Menu keys

| Key | Action |
|---|---|
| `1` to `5` | Open a menu item |
| `↑` / `↓` or `j` / `k` | Move the selection |
| `Home` / `End` | Jump to the first or last item |
| `PgUp` / `PgDn` | Move by one page |
| `Enter` | Open the selected item |
| `L` | Change the interface language |
| `Q` or `Esc` | Quit |

#### Input field keys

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

### Menu guide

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

### Command line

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

### Device limit helper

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

### Subscription manager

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

### Share

Paste a subscription URL (or press Enter to reuse the last served URL) and get:

- a QR code rendered in the terminal;
- `sing-box://`, `clash://`, `hiddify://` and `v2rayng://` import links.

The QR uses the optional `qrcode` package. The import links work without it.

### Security check

Accepts a subscription URL, a `happ://` link or a single node. It reports nodes
with:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- missing TLS for `vless`, `vmess` and `trojan`;
- weak Shadowsocks ciphers (`rc4-md5`, `*-cfb`, `chacha20`, ...);
- a plain `http://` subscription URL.

Full node URIs are not printed, so the report is safe to screenshot.

### Two layers of encrypted subscription

1. **Deep link encryption**: the whole subscription URL is packed into
   `happ://crypt...`. This is what non-Happ clients cannot read, and what the
   decryptor is mainly for.
2. **Response body encryption**: the URL is normal, but it carries `?key=keyNN`
   and the server returns an AES-128-GCM body with the tag in the
   `Encrypt-Tag` header (fixed IV `kkkkkkkkkkkk`). Use `--fetch` for that.

### Supported formats

| Format | Scheme | Cryptography |
|---|---|---|
| `crypt` | `happ://crypt/...` | RSA-1024, PKCS#1 v1.5, 128-byte blocks |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, 512-byte blocks |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 (salted and legacy layouts) |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, one block |

### How crypt5 works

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

### Files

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
`happ_decrypt.py`. They are public: they live inside the Happ and v2RayTun
clients and are published by `hpwnr`. An unknown `crypt5` marker means the table
no longer matches the current app version. In that case, replace that section
with a fresh table.

### Notes

- Use it only with subscriptions you are entitled to access.
- The tool does not bypass provider authentication. It only decodes links you
  already have.

### License

MIT. See `LICENSE`.

---

## Русский

### Что это

Дешифратор подписок **Happ** и **v2RayTun**: превращает ссылку
`happ://crypt...` обратно в обычный URL подписки, который понимают Karing,
sing-box, v2rayN, NekoBox, Clash, Hiddify и другие клиенты.

Весь инструмент: один файл `happ_decrypt.py`. Таблицы ключей и тест-векторы
встроены, поэтому больше ничего копировать не нужно.

### Возможности

| Область | Что внутри |
|---|---|
| Форматы | Все пять поколений `happ://crypt*` и `v2raytun://crypt/` |
| Обёртки | `happ://add/`, `v2raytun://import/`, `incy://add\|import/` и ссылки внутри `https://` |
| Загрузка | HTTP-запрос с расшифровкой тела AES-128-GCM |
| Интерфейс | Полноэкранный TUI на английском, русском и китайском |
| Подписки | Объединение провайдеров, дедупликация, diff, локальная раздача |
| Шаринг | QR-код в терминале и ссылки импорта для sing-box, Clash, Hiddify, v2rayNG |
| Безопасность | Проверка `allowInsecure`, отсутствия TLS, слабых шифров Shadowsocks и HTTP |
| Автоматизация | Одна команда, режим файла и JSON |
| Тесты | Встроенный набор из 26 проверок |

### Быстрый старт

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

В Windows можно запустить `happ-decrypt.cmd`. Он подставляет абсолютный путь и
не зависит от текущего каталога.

```bat
happ-decrypt.cmd
```

Нужен Python 3.9 или новее.

### Интерфейс

Скрипт открывает полноэкранное приложение в альтернативном буфере, поэтому
старые кадры не остаются в истории прокрутки. Главное меню выглядит так:

```text
╭─ HappDecrypt ──────────────────────────────────────────────────╮
│  v1.4.0   ·   Дешифратор подписок Happ / v2RayTun              │
├────────────────────────────────────────────────────────────────┤
│ ▸ 01   Расшифровать ссылку                                     │
│ ◇ 02   Обход лимита устройств (локальная раздача)              │
│ ▫ 03   Подписки (объединение, обновление, diff, раздача)       │
│ ► 04   Поделиться: QR-код и ссылки импорта                     │
│ ■ 05   Проверка безопасности                                   │
├────────────────────────────────────────────────────────────────┤
│ ↑/↓ выбор   ·   Enter открыть   ·   L язык   ·   Esc / Q выход │
╰────────────────────────────────────────────────────────────────╯
```

Детали оформления:

- Семантическая тема с 24-битным цветом, 256 цветами и откатом на 16 цветов.
- Градиентный логотип, подсветка выбранной строки и подсказки клавиш.
- Поле ввода в рамке с аккуратным каретом и горизонтальной прокруткой.
- Карточки результатов с переносом длинных URL.
- Спиннер во время сетевых запросов.
- Адаптивная вёрстка: всё выровнено и на узком, и на широком терминале.
- `--no-color` и `NO_COLOR` отключают цвета, оставляя интерфейс читаемым.

#### Клавиши меню

| Клавиша | Действие |
|---|---|
| `1` до `5` | Открыть пункт меню |
| `↑` / `↓` или `j` / `k` | Переместить выбор |
| `Home` / `End` | Первый или последний пункт |
| `PgUp` / `PgDn` | На страницу вверх или вниз |
| `Enter` | Открыть выбранный пункт |
| `L` | Сменить язык интерфейса |
| `Q` или `Esc` | Выход |

#### Клавиши поля ввода

| Клавиша | Действие |
|---|---|
| `Enter` | Подтвердить ввод |
| `Esc` | Отмена |
| `←` / `→` | Переместить каретку |
| `Home` / `End` | В начало или в конец |
| `Backspace` | Удалить символ перед каретой |
| `Delete` | Удалить символ после кареты |

Длинные ссылки прокручиваются внутри поля, поэтому каретка всегда остаётся
видимой. Подсказка под полем переводится вместе с остальным интерфейсом.

### Пункты меню

| # | Пункт | Что делает |
|---|---|---|
| 1 | Расшифровать ссылку | Вставь `happ://...` или `v2raytun://...` и получи исходный URL |
| 2 | Обход лимита устройств | Локальная раздача одной подписки с закреплённым HWID |
| 3 | Подписки | Добавление, удаление, список, обновление и раздача провайдеров |
| 4 | Поделиться | QR-код и ссылки импорта для URL подписки |
| 5 | Проверка безопасности | Поиск проблемных узлов и URL подписки |

Выбранный язык сохраняется в `~/.happ_decrypt.json`. Флаг `--lang en|ru|zh`
переопределяет его на один запуск.

### Командная строка

| Флаг | Описание |
|---|---|
| `LINK` | Одна ссылка `happ://` или `v2raytun://` |
| `-f`, `--file PATH` | Файл, по одной ссылке в строке (`#` комментарии разрешены) |
| `--fetch` | Скачать подписку и расшифровать тело AES-GCM |
| `--hwid ID` | Заголовок `X-HWID` для `--fetch` |
| `--ua NAME` | `User-Agent` для `--fetch` (по умолчанию `happ`) |
| `--json` | Вывод в JSON вместо простого текста |
| `--lang en\|ru\|zh` | Язык интерфейса на один запуск |
| `--no-color` | Отключить ANSI-цвета |
| `--self-test` | Запустить встроенные тесты |
| `--version` | Показать версию |

Примеры:

```bash
# интерактивное меню
python happ_decrypt.py

# одна ссылка
python happ_decrypt.py "happ://crypt5/..."

# файл, по одной ссылке в строке
python happ_decrypt.py --file links.txt

# скачать подписку и снять AES-GCM
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234 --ua happ

# --fetch принимает и зашифрованную ссылку
python happ_decrypt.py "happ://crypt5/..." --fetch

# JSON для скриптов
python happ_decrypt.py "happ://crypt4/..." --json

# тесты
python happ_decrypt.py --self-test
```

### Обход лимита устройств

Пункт **2** скачивает подписку с постоянным `X-HWID` (генерируется один раз и
хранится в `~/.happ_decrypt.json`), сохраняет список серверов в
`subscription.txt` и может раздать его остальной локальной сети по адресу
`http://<local-ip>:<port>/<token>`.

Что это реально меняет: когда остальные устройства берут подписку по локальному
URL, провайдер не видит их запросов, только один запрос от скрипта с
закреплённым HWID. То есть **если провайдер считает устройства по HWID**, все
они выглядят как одно устройство.

Чего это не делает: не создаёт дополнительную ёмкость. Серверы по-прежнему
подключаются с каждого устройства, поэтому лимиты по одновременным
подключениям или по разным IP проверяются на стороне провайдера и локально не
обходятся.

### Менеджер подписок

Список провайдеров хранится в `~/.happ_decrypt.json`:

- **Добавить**: имя, URL и при желании HWID. Подписка сразу проверяется.
- **Удалить**: по номеру.
- **Список**: провайдер, хост и число узлов в кэше.
- **Обновить**: скачивает все, убирает дубликаты (тот же host, port и ключ),
  переименовывает остальные в `[Провайдер] 01` и показывает, что изменилось.
- **Раздать**: поднимает локальный HTTP-сервер с объединённым списком и
  обновляет его каждые N часов (по умолчанию 6).

Объединённый список кэшируется в `~/.happ_decrypt_cache.json`, поэтому
временная недоступность провайдера не затирает последнюю рабочую версию.

### Поделиться

Вставь URL подписки (или нажми Enter, чтобы взять последний разданный) и получи:

- QR-код прямо в терминале;
- ссылки импорта `sing-box://`, `clash://`, `hiddify://`, `v2rayng://`.

QR использует пакет `qrcode`. Ссылки импорта работают и без него.

### Проверка безопасности

Принимает URL подписки, ссылку `happ://` или один узел. Показывает узлы с:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- отсутствием TLS для `vless`, `vmess`, `trojan`;
- слабыми шифрами Shadowsocks (`rc4-md5`, `*-cfb`, `chacha20`, ...);
- подпиской по обычному `http://`.

Полные URI не печатаются, так что отчёт можно спокойно скриншотить.

### Два уровня шифрования

1. **Deep link**: вся ссылка упакована в `happ://crypt...` (пять поколений,
   включая `crypt5` с RSA-4096 + ChaCha20-Poly1305).
2. **Тело подписки**: обычный URL с `?key=keyNN`, сервер отдаёт AES-128-GCM
   тело и тег в заголовке `Encrypt-Tag`. Для этого используй `--fetch`.

### Поддерживаемые форматы

`happ://crypt/` (RSA-1024), `crypt2/3/4` (RSA-4096, PKCS#1 v1.5),
`crypt5` (RSA-4096 + ChaCha20-Poly1305, salted и legacy),
`v2raytun://crypt/` (RSA-4096). Обёртки `happ://add/`, `v2raytun://import/`,
`incy://add|import/` и ссылки внутри `https://` разворачиваются автоматически.

### Файлы и тесты

| Файл | Назначение |
|---|---|
| `happ_decrypt.py` | Весь инструмент (логика, ключи, тест-векторы) |
| `happ-decrypt.cmd` | Запуск в Windows (абсолютный путь) |
| `requirements.txt` | `cryptography`, `qrcode` |
| `README.md` | Этот документ |
| `LICENSE` | Лицензия MIT |

Рабочие файлы создаются автоматически:

| Файл | Содержимое |
|---|---|
| `~/.happ_decrypt.json` | Язык, HWID и сохранённые подписки |
| `~/.happ_decrypt_cache.json` | Кэш объединённой подписки и последний diff |
| `subscription.txt` | Список узлов из помощника устройств |

```bash
python happ_decrypt.py --self-test   # 26 проверок
```

### Лицензия

MIT. См. `LICENSE`.

---

## 中文

### 这是什么

**Happ / v2RayTun** 订阅链接解密器。把 `happ://crypt...` 链接还原成普通的
订阅 URL，Karing、sing-box、v2rayN、NekoBox、Clash、Hiddify 等客户端都能
直接使用。

整个工具就是一个 `happ_decrypt.py`。密钥表和测试向量都已内嵌，无需其他文件。

### 功能

| 方面 | 内容 |
|---|---|
| 格式 | 全部五代 `happ://crypt*` 以及 `v2raytun://crypt/` |
| 包装链接 | `happ://add/`、`v2raytun://import/`、`incy://add\|import/` 以及 `https://` 中的链接 |
| 下载 | HTTP 请求并解密 AES-128-GCM 响应体 |
| 界面 | 英文、俄文和中文的全屏终端界面 |
| 订阅 | 合并服务商、去重、刷新差异、本地转发 |
| 分享 | 终端二维码以及 sing-box、Clash、Hiddify、v2rayNG 导入链接 |
| 安全 | 检查 `allowInsecure`、缺少 TLS、弱 Shadowsocks 加密和 HTTP |
| 自动化 | 单条命令、文件模式和 JSON 输出 |
| 测试 | 内置 26 项检查 |

### 快速开始

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

Windows 下也可以运行 `happ-decrypt.cmd`。它使用绝对路径，不受当前目录影响。

```bat
happ-decrypt.cmd
```

需要 Python 3.9 或更高版本。

### 界面

脚本在备用屏幕缓冲区中打开全屏界面，所以旧画面不会留在滚动历史里。主菜单
如下：

```text
╭─ HappDecrypt ─────────────────────────────────────────────╮
│  v1.4.0   ·   Happ / v2RayTun 订阅解密器                  │
├───────────────────────────────────────────────────────────┤
│ ▸ 01   解密一条链接                                       │
│ ◇ 02   设备限制助手(本地转发订阅)                         │
│ ▫ 03   订阅管理(合并、刷新、差异、转发)                   │
│ ► 04   分享:二维码和导入链接                              │
│ ■ 05   安全检查                                           │
├───────────────────────────────────────────────────────────┤
│ ↑/↓ 选择   ·   Enter 打开   ·   L 语言   ·   Esc / Q 退出 │
╰───────────────────────────────────────────────────────────╯
```

界面细节：

- 语义化配色，支持 24 位真彩色、256 色和 16 色回退。
- 渐变标志、选中行高亮和行内按键提示。
- 带边框的输入框，自定义光标和水平滚动。
- 结果卡片，长 URL 自动换行。
- 网络请求时显示旋转指示器。
- 自适应布局，窄终端和宽终端都能对齐。
- `--no-color` 和 `NO_COLOR` 可关闭颜色，布局仍然清晰。

#### 菜单按键

| 按键 | 功能 |
|---|---|
| `1` 到 `5` | 打开菜单项 |
| `↑` / `↓` 或 `j` / `k` | 移动选择 |
| `Home` / `End` | 跳到第一项或最后一项 |
| `PgUp` / `PgDn` | 向上或向下翻页 |
| `Enter` | 打开选中项 |
| `L` | 切换界面语言 |
| `Q` 或 `Esc` | 退出 |

#### 输入框按键

| 按键 | 功能 |
|---|---|
| `Enter` | 确认输入 |
| `Esc` | 取消 |
| `←` / `→` | 移动光标 |
| `Home` / `End` | 跳到开头或结尾 |
| `Backspace` | 删除光标前的字符 |
| `Delete` | 删除光标后的字符 |

长链接会在输入框内水平滚动，光标始终可见。输入框下方的提示也会随界面语言
一起切换。

### 菜单说明

| # | 项目 | 作用 |
|---|---|---|
| 1 | 解密链接 | 粘贴 `happ://...` 或 `v2raytun://...` 并得到原始 URL |
| 2 | 设备限制助手 | 用固定 HWID 本地转发一个订阅 |
| 3 | 订阅管理 | 添加、删除、列表、刷新和转发多个服务商 |
| 4 | 分享 | 订阅 URL 的二维码和导入链接 |
| 5 | 安全检查 | 标记有风险的节点和订阅 URL |

语言选择保存在 `~/.happ_decrypt.json`。`--lang en|ru|zh` 可以临时覆盖。

### 命令行

| 参数 | 说明 |
|---|---|
| `LINK` | 一条 `happ://` 或 `v2raytun://` 链接 |
| `-f`, `--file PATH` | 每行一条链接的文件（允许 `#` 注释） |
| `--fetch` | 下载订阅并解密 AES-GCM 响应体 |
| `--hwid ID` | `--fetch` 使用的 `X-HWID` 头 |
| `--ua NAME` | `--fetch` 使用的 `User-Agent`（默认 `happ`） |
| `--json` | 输出 JSON |
| `--lang en\|ru\|zh` | 本次运行的界面语言 |
| `--no-color` | 关闭 ANSI 颜色 |
| `--self-test` | 运行内置测试 |
| `--version` | 显示版本 |

示例：

```bash
# 交互式菜单
python happ_decrypt.py

# 单条链接
python happ_decrypt.py "happ://crypt5/..."

# 文件,每行一条链接
python happ_decrypt.py --file links.txt

# 获取订阅并解密 AES-GCM 响应体
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234 --ua happ

# --fetch 也可以直接传入加密链接
python happ_decrypt.py "happ://crypt5/..." --fetch

# JSON 输出
python happ_decrypt.py "happ://crypt4/..." --json

# 测试
python happ_decrypt.py --self-test
```

### 设备限制助手

菜单第 **2** 项会用固定的 `X-HWID`（首次生成后保存在
`~/.happ_decrypt.json`）获取订阅，把节点列表保存到 `subscription.txt`，
并可通过 `http://<local-ip>:<port>/<token>` 分享给局域网内的其他设备。

实际改变的是:其他设备从本地 URL 导入订阅时,服务商看不到它们的订阅请求,
只会看到脚本这一次带固定 HWID 的请求。因此**如果服务商按 HWID 统计设备**,
所有设备看起来就是同一台。

它做不到的:增加真实容量。节点仍然从每台设备直接连接,所以并发连接数或
不同 IP 的限制由服务商侧执行,无法在本地绕过。

### 订阅管理

服务商列表保存在 `~/.happ_decrypt.json`:

- **添加**:名称、URL 和可选的 HWID。会先拉取一次验证。
- **删除**:按编号。
- **列表**:服务商、主机和缓存的节点数。
- **刷新**:拉取全部,去掉重复节点(相同 host、port 和密钥),其余重命名为
  `[服务商] 01`,并显示自上次刷新以来的变化。
- **转发**:启动本地 HTTP 服务器提供合并后的列表,并每 N 小时自动刷新
  (默认 6)。

合并结果缓存到 `~/.happ_decrypt_cache.json`,服务商暂时不可用也不会覆盖
上一次可用的版本。

### 分享

粘贴订阅 URL(或按 Enter 使用上次转发的 URL),即可得到:

- 终端里的二维码;
- `sing-box://`、`clash://`、`hiddify://`、`v2rayng://` 导入链接。

二维码需要 `qrcode` 包。导入链接不需要它。

### 安全检查

接受订阅 URL、`happ://` 链接或单个节点,标出:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- `vless`、`vmess`、`trojan` 缺少 TLS;
- 弱 Shadowsocks 加密(`rc4-md5`、`*-cfb`、`chacha20` 等);
- 使用普通 `http://` 的订阅地址。

完整 URI 不会打印,报告可以直接截图。

### 两层加密

1. **深链接**:整条订阅 URL 封装在 `happ://crypt...` 中(共五代,`crypt5`
   使用 RSA-4096 + ChaCha20-Poly1305,包含 salted 与 legacy 两种布局)。
2. **响应体**:普通 URL 带 `?key=keyNN`,服务器返回 AES-128-GCM 响应体,
   认证标签放在 `Encrypt-Tag` 头中。使用 `--fetch` 获取。

### 支持格式

`happ://crypt/`(RSA-1024)、`crypt2/3/4`(RSA-4096,PKCS#1 v1.5)、
`crypt5`(RSA-4096 + ChaCha20-Poly1305)、`v2raytun://crypt/`(RSA-4096)。
`happ://add/`、`v2raytun://import/`、`incy://add|import/` 以及嵌入在
`https://` 中的链接会自动展开。

### 文件与测试

| 文件 | 用途 |
|---|---|
| `happ_decrypt.py` | 全部功能(逻辑、密钥、测试向量) |
| `happ-decrypt.cmd` | Windows 启动器(绝对路径) |
| `requirements.txt` | `cryptography`, `qrcode` |
| `README.md` | 本文档 |
| `LICENSE` | MIT 许可证 |

运行时文件会自动创建:

| 文件 | 内容 |
|---|---|
| `~/.happ_decrypt.json` | 语言、HWID 和已保存的订阅 |
| `~/.happ_decrypt_cache.json` | 合并订阅缓存和最后一次差异 |
| `subscription.txt` | 设备助手保存的节点列表 |

```bash
python happ_decrypt.py --self-test   # 26 项检查
```

### 许可证

MIT。见 `LICENSE`。
