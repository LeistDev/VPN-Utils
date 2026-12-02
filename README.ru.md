# VPN-Utils / HappDecrypt

**Дешифратор подписок Happ и v2RayTun: превращает `happ://...` обратно в обычные `https://` URL.**

[English](README.md) · **Русский** · [中文](README.zh.md)

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

![Главное меню HappDecrypt](images/menu.png)

Один Python-файл со встроенными ключами и тест-векторами. Всего две pip-зависимости.

## Быстрый старт

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

В Windows проще запустить `happ-decrypt.cmd`. Нужен Python 3.9 или новее.

Уже есть ссылка? Расшифруй одной командой:

```bash
python happ_decrypt.py "happ://crypt5/..."
```

## Что внутри

- Все поколения `happ://crypt*`, `v2raytun://crypt/` и популярные обёртки.
- Одна ссылка, файл ссылок или HTTP-подписка с телом AES-128-GCM.
- Менеджер подписок: объединение провайдеров, дедупликация, diff и локальная раздача.
- QR-код и ссылки импорта для sing-box, Clash, Hiddify и v2rayNG.
- Проверка `allowInsecure`, отсутствия TLS, слабых шифров Shadowsocks и обычного HTTP.
- Аккуратный интерфейс на английском, русском и китайском.

## Скриншоты

**Расшифровка ссылки**

![Расшифровка ссылки](images/decrypt.png)

**Подписки**

![Подписки](images/subscriptions.png)

**Проверка безопасности**

![Проверка безопасности](images/security.png)

## Меню

| # | Пункт | Что делает |
|---|---|---|
| 1 | Расшифровать ссылку | Вставь `happ://...` или `v2raytun://...` и получи исходный URL |
| 2 | Обход лимита устройств | Локальная раздача одной подписки с закреплённым HWID |
| 3 | Подписки | Добавление, удаление, список, обновление и раздача провайдеров |
| 4 | Поделиться | QR-код и ссылки импорта для URL подписки |
| 5 | Проверка безопасности | Поиск проблемных узлов и URL подписки |

| Клавиша | Действие |
|---|---|
| `1` до `5` | Открыть пункт меню |
| `↑` / `↓`, `j` / `k` | Переместить выбор |
| `Home` / `End`, `PgUp` / `PgDn` | Первый, последний пункт или страница |
| `Enter` | Открыть выбранный пункт |
| `L` | Сменить язык |
| `Q` / `Esc` | Выход |

Выбранный язык сохраняется в `~/.happ_decrypt.json`.

## Командная строка

| Флаг | Описание |
|---|---|
| `LINK` | Одна ссылка `happ://` или `v2raytun://` |
| `-f`, `--file PATH` | Файл, по одной ссылке в строке (`#` комментарии разрешены) |
| `--fetch` | Скачать подписку и расшифровать тело AES-GCM |
| `--hwid ID` | Заголовок `X-HWID` для `--fetch` |
| `--ua NAME` | `User-Agent` для `--fetch` (по умолчанию `happ`) |
| `--json` | Вывод в JSON |
| `--lang en\|ru\|zh` | Язык интерфейса на один запуск |
| `--no-color` | Отключить ANSI-цвета |
| `--self-test` | Запустить встроенные тесты |
| `--version` | Показать версию |

```bash
# интерактивное меню
python happ_decrypt.py

# одна ссылка
python happ_decrypt.py "happ://crypt5/..."

# файл, по одной ссылке в строке
python happ_decrypt.py --file links.txt

# скачать подписку и снять AES-GCM
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234

# JSON для скриптов
python happ_decrypt.py "happ://crypt4/..." --json
```

## Обход лимита устройств

Пункт **2** скачивает подписку с постоянным `X-HWID`, сохраняет серверы в `subscription.txt` и может раздать их локальной сети. Это помогает, если провайдер считает устройства по HWID. Лимиты по одновременным подключениям или разным IP так не обойти.

## Менеджер подписок

Пункт **3** хранит любое число провайдеров в `~/.happ_decrypt.json`:

- **Добавить**: имя, URL и при желании HWID. Подписка сразу проверяется.
- **Удалить**: по номеру.
- **Список**: провайдер, хост и число узлов в кэше.
- **Обновить**: убрать дубликаты, переименовать остальные в `[Провайдер] 01` и показать изменения.
- **Раздать**: поднять локальный HTTP-сервер и обновлять его каждые N часов (по умолчанию 6).

Объединённый список кэшируется в `~/.happ_decrypt_cache.json`, поэтому временная недоступность провайдера не затирает последнюю рабочую версию.

## Поделиться и безопасность

**Поделиться** (пункт 4) показывает QR-код в терминале и ссылки импорта `sing-box://`, `clash://`, `hiddify://` и `v2rayng://`.

**Проверка безопасности** (пункт 5) принимает URL подписки, ссылку `happ://` или один узел и показывает `allowInsecure`, отсутствие TLS, слабые шифры Shadowsocks и обычный `http://`. Полные URI не печатаются.

## Технические детали

<details>
<summary>Поддерживаемые форматы</summary>

| Формат | Схема | Криптография |
|---|---|---|
| `crypt` | `happ://crypt/...` | RSA-1024, PKCS#1 v1.5, блоки по 128 байт |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, блоки по 512 байт |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, один блок |

</details>

<details>
<summary>Два уровня шифрования</summary>

1. **Deep link**: вся ссылка подписки упакована в `happ://crypt...`.
2. **Тело ответа**: обычный URL с `?key=keyNN` возвращает тело AES-128-GCM и тег в заголовке `Encrypt-Tag`. Для этого используй `--fetch`.

</details>

<details>
<summary>Как работает crypt5</summary>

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
<summary>Файлы и рабочие данные</summary>

| Файл | Назначение |
|---|---|
| `happ_decrypt.py` | Весь инструмент (логика, ключи, тест-векторы) |
| `happ-decrypt.cmd` | Запуск в Windows |
| `requirements.txt` | `cryptography`, `qrcode` |
| `images/` | Скриншоты для README |

Рабочие файлы создаются автоматически:

| Файл | Содержимое |
|---|---|
| `~/.happ_decrypt.json` | Язык, HWID и сохранённые подписки |
| `~/.happ_decrypt_cache.json` | Кэш объединённой подписки и последний diff |
| `subscription.txt` | Список узлов из помощника устройств |

</details>

<details>
<summary>Самопроверка и ключи</summary>

`--self-test` запускает 26 проверок: векторы NIST AES-128-GCM, вектор RFC 8439 ChaCha20-Poly1305 и 23 сквозные ссылки.

```bash
python happ_decrypt.py --self-test
```

RSA и AES ключи встроены в раздел `Key material` файла `happ_decrypt.py`. Они публичные: лежат внутри клиентов Happ и v2RayTun и опубликованы проектом `hpwnr`. Если появится новый маркер `crypt5`, замени этот раздел свежей таблицей ключей.

</details>

## Примечания

- Используй только с подписками, к которым у тебя есть доступ.
- Инструмент не обходит авторизацию провайдера. Он только декодирует ссылки, которые у тебя уже есть.

## Лицензия

MIT. См. `LICENSE`.
