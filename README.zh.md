# VPN-Utils / HappDecrypt

**把 Happ / v2RayTun 订阅链接还原成普通的 `https://` URL。**

[English](README.md) · [Русский](README.ru.md) · **中文**

[![Python](https://img.shields.io/badge/python-3.9%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)
[![Dependencies](https://img.shields.io/badge/deps-cryptography%20%7C%20qrcode-8957e5)](requirements.txt)

```text
happ://crypt5/neirJDWaFpKE...   ->   https://vpn.example/api/v1/client/subscribe?token=...
```

单个 Python 文件。密钥表和测试向量都已内嵌,只需要脚本和两个 pip 依赖。

---

## 这是什么

**Happ / v2RayTun** 订阅链接解密器。把 `happ://crypt...` 链接还原成普通的
订阅 URL，Karing、sing-box、v2rayN、NekoBox、Clash、Hiddify 等客户端都能
直接使用。

整个工具就是一个 `happ_decrypt.py`。密钥表和测试向量都已内嵌，无需其他文件。

## 功能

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

## 快速开始

```bash
python -m pip install -r requirements.txt
python happ_decrypt.py
```

Windows 下也可以运行 `happ-decrypt.cmd`。它使用绝对路径，不受当前目录影响。

```bat
happ-decrypt.cmd
```

需要 Python 3.9 或更高版本。

## 界面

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

### 菜单按键

| 按键 | 功能 |
|---|---|
| `1` 到 `5` | 打开菜单项 |
| `↑` / `↓` 或 `j` / `k` | 移动选择 |
| `Home` / `End` | 跳到第一项或最后一项 |
| `PgUp` / `PgDn` | 向上或向下翻页 |
| `Enter` | 打开选中项 |
| `L` | 切换界面语言 |
| `Q` 或 `Esc` | 退出 |

### 输入框按键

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

## 菜单说明

| # | 项目 | 作用 |
|---|---|---|
| 1 | 解密链接 | 粘贴 `happ://...` 或 `v2raytun://...` 并得到原始 URL |
| 2 | 设备限制助手 | 用固定 HWID 本地转发一个订阅 |
| 3 | 订阅管理 | 添加、删除、列表、刷新和转发多个服务商 |
| 4 | 分享 | 订阅 URL 的二维码和导入链接 |
| 5 | 安全检查 | 标记有风险的节点和订阅 URL |

语言选择保存在 `~/.happ_decrypt.json`。`--lang en|ru|zh` 可以临时覆盖。

## 命令行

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

## 设备限制助手

菜单第 **2** 项会用固定的 `X-HWID`（首次生成后保存在
`~/.happ_decrypt.json`）获取订阅，把节点列表保存到 `subscription.txt`，
并可通过 `http://<local-ip>:<port>/<token>` 分享给局域网内的其他设备。

实际改变的是:其他设备从本地 URL 导入订阅时,服务商看不到它们的订阅请求,
只会看到脚本这一次带固定 HWID 的请求。因此**如果服务商按 HWID 统计设备**,
所有设备看起来就是同一台。

它做不到的:增加真实容量。节点仍然从每台设备直接连接,所以并发连接数或
不同 IP 的限制由服务商侧执行,无法在本地绕过。

## 订阅管理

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

## 分享

粘贴订阅 URL(或按 Enter 使用上次转发的 URL),即可得到:

- 终端里的二维码;
- `sing-box://`、`clash://`、`hiddify://`、`v2rayng://` 导入链接。

二维码需要 `qrcode` 包。导入链接不需要它。

## 安全检查

接受订阅 URL、`happ://` 链接或单个节点,标出:

- `allowInsecure` / `insecure` / `skip-cert-verify`;
- `vless`、`vmess`、`trojan` 缺少 TLS;
- 弱 Shadowsocks 加密(`rc4-md5`、`*-cfb`、`chacha20` 等);
- 使用普通 `http://` 的订阅地址。

完整 URI 不会打印,报告可以直接截图。

## 两层加密

1. **深链接**:整条订阅 URL 封装在 `happ://crypt...` 中(共五代,`crypt5`
   使用 RSA-4096 + ChaCha20-Poly1305,包含 salted 与 legacy 两种布局)。
2. **响应体**:普通 URL 带 `?key=keyNN`,服务器返回 AES-128-GCM 响应体,
   认证标签放在 `Encrypt-Tag` 头中。使用 `--fetch` 获取。

## 支持格式

`happ://crypt/`(RSA-1024)、`crypt2/3/4`(RSA-4096,PKCS#1 v1.5)、
`crypt5`(RSA-4096 + ChaCha20-Poly1305)、`v2raytun://crypt/`(RSA-4096)。
`happ://add/`、`v2raytun://import/`、`incy://add|import/` 以及嵌入在
`https://` 中的链接会自动展开。

## 文件与测试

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

## 许可证

MIT。见 `LICENSE`。
