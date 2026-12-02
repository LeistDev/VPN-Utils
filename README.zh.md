# VPN-Utils / HappDecrypt

**把 Happ / v2RayTun 订阅链接还原成普通的 `https://` URL。**

[English](README.md) · [Русский](README.ru.md) · **中文**

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

![HappDecrypt 主菜单](images/menu.png)

单个 Python 文件,密钥和测试向量已内嵌。只有两个 pip 依赖。

## 快速开始

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

Windows 下可以双击 `happ-decrypt.cmd`。需要 Python 3.9 或更高版本。

已有链接?用一条命令解密:

```bash
python happ_decrypt.py "happ://crypt5/..."
```

## 功能

- 全部 `happ://crypt*`、`v2raytun://crypt/` 和常见包装链接。
- 单条链接、链接文件,或带 AES-128-GCM 响应体的 HTTP 订阅。
- 订阅管理:合并服务商、去重、刷新差异、本地转发。
- sing-box、Clash、Hiddify 和 v2rayNG 的二维码和导入链接。
- 检查 `allowInsecure`、缺少 TLS、弱 Shadowsocks 加密和普通 HTTP。
- 英文、俄文和中文的终端界面。

## 截图

**解密链接**

![解密链接](images/decrypt.png)

**订阅**

![订阅](images/subscriptions.png)

**安全检查**

![安全检查](images/security.png)

## 菜单

| # | 项目 | 作用 |
|---|---|---|
| 1 | 解密链接 | 粘贴 `happ://...` 或 `v2raytun://...` 并得到原始 URL |
| 2 | 设备限制助手 | 用固定 HWID 本地转发一个订阅 |
| 3 | 订阅管理 | 添加、删除、列表、刷新和转发服务商 |
| 4 | 分享 | 订阅 URL 的二维码和导入链接 |
| 5 | 安全检查 | 标记有风险的节点和订阅 URL |

| 按键 | 功能 |
|---|---|
| `1` 到 `5` | 打开菜单项 |
| `↑` / `↓`, `j` / `k` | 移动选择 |
| `Home` / `End`, `PgUp` / `PgDn` | 第一项、最后一项或翻页 |
| `Enter` | 打开选中项 |
| `L` | 切换语言 |
| `Q` / `Esc` | 退出 |

语言选择保存在 `~/.happ_decrypt.json`。

## 命令行

| 参数 | 说明 |
|---|---|
| `LINK` | 一条 `happ://` 或 `v2raytun://` 链接 |
| `-f`, `--file PATH` | 每行一条链接的文件(`#` 注释允许) |
| `--fetch` | 下载订阅并解密 AES-GCM 响应体 |
| `--hwid ID` | `--fetch` 使用的 `X-HWID` 头 |
| `--ua NAME` | `--fetch` 使用的 `User-Agent`(默认 `happ`) |
| `--json` | 输出 JSON |
| `--lang en\|ru\|zh` | 本次运行的界面语言 |
| `--no-color` | 关闭 ANSI 颜色 |
| `--self-test` | 运行内置测试 |
| `--version` | 显示版本 |

```bash
# 交互式菜单
python happ_decrypt.py

# 单条链接
python happ_decrypt.py "happ://crypt5/..."

# 文件,每行一条链接
python happ_decrypt.py --file links.txt

# 获取订阅并解密 AES-GCM 响应体
python happ_decrypt.py "https://vpn.example/sub/abc?key=key02" --fetch --hwid 1234

# JSON 输出
python happ_decrypt.py "happ://crypt4/..." --json
```

## 设备限制助手

菜单第 **2** 项会用固定的 `X-HWID` 获取订阅,把节点保存到 `subscription.txt`,并可以分享给局域网。它只在服务商按 HWID 统计设备时有效。并发连接数或不同 IP 的限制无法在本地绕过。

## 订阅管理

菜单第 **3** 项把任意数量的服务商保存在 `~/.happ_decrypt.json`:

- **添加**:名称、URL 和可选 HWID。会先验证一次。
- **删除**:按编号。
- **列表**:服务商、主机和缓存的节点数。
- **刷新**:去掉重复节点,其余重命名为 `[服务商] 01`,并显示变化。
- **转发**:启动本地 HTTP 服务器,并每 N 小时自动刷新(默认 6)。

合并结果缓存到 `~/.happ_decrypt_cache.json`,服务商暂时不可用也不会覆盖上一次可用的版本。

## 分享与安全检查

**分享**(第 4 项)显示终端二维码,以及 `sing-box://`、`clash://`、`hiddify://` 和 `v2rayng://` 导入链接。

**安全检查**(第 5 项)接受订阅 URL、`happ://` 链接或单个节点,标出 `allowInsecure`、缺少 TLS、弱 Shadowsocks 加密和普通 `http://`。完整 URI 不会打印。

## 技术细节

<details>
<summary>支持格式</summary>

| 格式 | 方案 | 加密 |
|---|---|---|
| `crypt` | `happ://crypt/...` | RSA-1024, PKCS#1 v1.5, 128 字节块 |
| `crypt2` | `happ://crypt2/...` | RSA-4096, PKCS#1 v1.5, 512 字节块 |
| `crypt3` | `happ://crypt3/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt4` | `happ://crypt4/...` | RSA-4096, PKCS#1 v1.5 |
| `crypt5` | `happ://crypt5/...` | RSA-4096 + ChaCha20-Poly1305 |
| v2RayTun | `v2raytun://crypt/...` | RSA-4096, PKCS#1 v1.5, 单块 |

</details>

<details>
<summary>两层加密</summary>

1. **深链接**:整条订阅 URL 封装在 `happ://crypt...` 中。
2. **响应体**:普通 URL 带 `?key=keyNN`,服务器返回 AES-128-GCM 响应体,标签放在 `Encrypt-Tag` 头中。使用 `--fetch`。

</details>

<details>
<summary>crypt5 原理</summary>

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
<summary>文件和运行时数据</summary>

| 文件 | 用途 |
|---|---|
| `happ_decrypt.py` | 全部功能(逻辑、密钥、测试向量) |
| `happ-decrypt.cmd` | Windows 启动器 |
| `requirements.txt` | `cryptography`, `qrcode` |
| `images/` | README 截图 |

运行时文件会自动创建:

| 文件 | 内容 |
|---|---|
| `~/.happ_decrypt.json` | 语言、HWID 和已保存的订阅 |
| `~/.happ_decrypt_cache.json` | 合并订阅缓存和最后一次差异 |
| `subscription.txt` | 设备助手保存的节点列表 |

</details>

<details>
<summary>自检和密钥</summary>

`--self-test` 运行 26 项检查:NIST AES-128-GCM 向量、RFC 8439 ChaCha20-Poly1305 向量和 23 条端到端链接。

```bash
python happ_decrypt.py --self-test
```

RSA 和 AES 密钥内嵌在 `happ_decrypt.py` 的 `Key material` 部分。它们是公开的:位于 Happ 和 v2RayTun 客户端内,由 `hpwnr` 项目发布。如果出现新的 `crypt5` 标记,请用新的密钥表替换该部分。

</details>

## 说明

- 仅用于你有权访问的订阅。
- 工具不会绕过服务商认证,只解码你已经拥有的链接。

## 许可证

MIT。见 `LICENSE`。
