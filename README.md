# FRP Link

**FRP Link** 是一个面向 Apple Silicon Mac 的原生 macOS 图形客户端。它把官方 `frpc` 集成到 SwiftUI 桌面界面中，让你用表单管理服务器和转发规则，不必手写客户端配置文件或在终端里管理 `frpc` 进程。

- **项目主页：** https://github.com/Engine027/FRP-Link
- **下载页面：** https://github.com/Engine027/FRP-Link/releases/latest

> FRP Link 只负责客户端。你仍需准备一台可从 Mac 访问的 FRP 服务端，并在服务器上安装、运行 `frps`。请只转发你拥有或获准访问的服务。

## 功能一览

- **原生 macOS 应用**：SwiftUI 界面，针对 Apple Silicon（`arm64`）构建，最低支持 macOS 13。
- **四类隧道**：TCP、UDP、HTTP、HTTPS；每条隧道可单独启用或停用。
- **菜单栏常驻**：关闭主窗口后应用继续运行，可从菜单栏查看状态、打开窗口或断开连接。
- **连接与状态**：显示服务器连接状态、单条隧道启动状态和运行日志；登录成功后网络中断时由 `frpc` 自动重连。
- **启动选项**：可选登录 Mac 时启动，以及启动时连接当前选中的服务器。
- **传输加密**：客户端始终启用 TLS，新建服务器默认不验证服务端证书，可直接连接使用默认自签证书的 frps；也可主动开启证书验证，支持系统 CA 和私有 CA。
- **凭据保护**：Token 保存到当前 Mac 的钥匙串，不写入服务器配置文件、临时 `frpc` 配置或命令行参数。
- **内置 FRP 客户端**：随应用提供官方 `frpc` v0.72.1 Apple Silicon 二进制及其 Apache-2.0 许可证。

## 下载与安装

发布版会在 GitHub Releases 提供 Apple Silicon 安装包。下载 `.zip` 后解压，将 `FRP Link.app` 拖到“应用程序”文件夹，再启动应用。

当前本地构建是 ad-hoc 签名，**没有 Apple Developer ID 签名和 notarization（公证）**。首次打开时，macOS 可能提示无法验证开发者；请只运行你信任来源的构建。面向公众正式分发前，应使用开发者证书签名并完成 Apple 公证。

## 快速开始

### 1. 准备 FRP 服务端

在有公网访问能力的服务器上安装与客户端兼容的 FRP v0.72.x，并创建 `frps.toml`。以下是启用 Token 并强制 TLS 的最小示例；请替换为高强度随机 Token：

```toml
bindPort = 7000

# 客户端与服务端必须使用相同的 Token。
auth.method = "token"
auth.token = "请替换为高强度随机值"

# 使用 frps 默认生成的证书即可保持 TLS 加密。
transport.tls.force = true

# 仅在使用 HTTP / HTTPS 隧道时启用，并按实际端口调整。
# vhostHTTPPort = 8080
# vhostHTTPSPort = 8443
```

启动服务端：

```sh
frps -c /etc/frp/frps.toml
```

具体配置项请以 [FRP v0.72.1 官方配置示例](https://github.com/fatedier/frp/blob/v0.72.1/conf/frps_full_example.toml) 和 [FRP 官方中文说明](https://github.com/fatedier/frp/blob/v0.72.1/README_zh.md) 为准。不要把示例 Token 原样用于实际服务器。

### 2. 配置 macOS 客户端

1. 打开 FRP Link，在“隧道管理”页面添加服务器。
2. 填写名称（可选）、服务端 IP 或域名和 `frps` 监听端口。服务端没有设置 Token 时，保持“使用 Token”关闭；设置了 Token 时才开启并填写一致的值。
3. 新建服务器默认只加密传输，不验证服务端证书，无需准备 CA 文件。如需验证服务器身份，开启“验证服务端证书（可选）”；使用私有 CA 时，再选择对应的 PEM CA 文件。
4. 添加隧道，选择协议，填写本地服务地址及端口。
5. 对 TCP / UDP 填写服务器侧的远程端口；对 HTTP / HTTPS 填写绑定到服务器的域名。
6. 启用需要的隧道，保存后点击“连接服务器”。

一次连接管理一台服务器，并启动该服务器所有已启用的隧道。连接期间服务器和隧道配置会锁定；请先断开，再修改。

证书验证开关仅对当前服务器生效，并会保存到本机配置中。旧配置保留原来的验证行为，需要时可在“编辑服务器”关闭验证。关闭验证后仍使用 TLS 加密，但无法确认服务器身份，存在被冒充的风险；Token 认证仍须与服务端保持一致。

“使用 Token”默认关闭；已有 Token 的旧配置保持启用。关闭后不读取钥匙串、不发送已保存的 Token，原凭据仍保留，以便需要时重新启用。macOS 弹出钥匙串授权时，要求的是 Mac 登录钥匙串密码，和 FRP 服务端 Token 不同。

若日志显示客户端“未使用 Token”后仍出现 `token in login doesn't match token from configuration`，请先确认服务器地址和端口指向预期的 `frps`，并检查该进程实际加载的配置（包括 `auth.token` 和 `auth.tokenSource`）。例如用 `frps -c /etc/frp/frps.toml` 明确指定配置文件。只有服务端实际配置了 Token 时，客户端才需要启用并填写同一个值。

开启证书验证时，frps 需配置 `transport.tls.certFile` 和 `transport.tls.keyFile`，证书由客户端信任的 CA 签发，SAN 包含连接使用的 IP 或域名。若日志出现 `invalid certificate subject name`，应更换包含正确 SAN 的证书，或关闭“验证服务端证书”；单独导入 CA 无法补全缺失的 SAN。

### 3. 配置域名与防火墙

- **TCP / UDP**：开放 `frps` 的 `bindPort`，并在服务器防火墙或云安全组中放行每条隧道使用的远程端口。只开放 FRP 登录端口并不会自动开放转发端口。
- **HTTP**：配置 `vhostHTTPPort`，将域名 DNS 解析到 FRP 服务器，并允许客户端访问该虚拟主机端口。
- **HTTPS**：配置 `vhostHTTPSPort` 并设置域名解析。FRP 根据 TLS SNI 选择隧道；HTTPS 证书由被转发到的本地服务提供，不由 FRP Link 自动签发或配置。
- 若使用非标准 HTTP / HTTPS 访问端口，访问 URL 时需显式带上端口。

### 4. 用测试页验证穿透（可选）

在运行 FRP Link 的 Mac 上双击源码目录里的 [启动测试.command](Demo/启动测试.command)，输入本地端口或回车使用 `18765`。测试页使用 Python 3 标准库，也可以在项目根目录运行 `python3 Demo/server.py --port 18765`。

1. 本机打开 <http://127.0.0.1:18765/>，记下服务识别码。自定义端口时，请同步修改网址和隧道的本地端口。
2. 在 FRP Link 添加 **TCP** 隧道，本地地址填 `127.0.0.1`，本地端口填 `18765`。远程端口选服务器允许且空闲的端口，例如 `28080`。保存并连接。
3. 手机关闭 Wi-Fi，使用移动网络打开 `http://服务器公网地址:28080/`。点击“重新检测”，确认显示 HTTP 200，且服务识别码与 Mac 上的一致。

测试服务只监听本机回环地址，每次启动会生成新的识别码。测试结束后在终端按 Control + C 停止服务，并停用测试隧道。

## 隧道参数

| 类型 | 本地目标 | 远程参数 | 常见用途 |
| --- | --- | --- | --- |
| TCP | 地址与端口 | 服务器侧远程端口 | SSH、远程桌面、自建 TCP 服务 |
| UDP | 地址与端口 | 服务器侧远程端口 | UDP 服务、部分游戏或语音服务 |
| HTTP | 地址与端口 | 自定义域名 | 网站或 HTTP API |
| HTTPS | 地址与端口 | 自定义域名 | 由本地服务终止 TLS 的 HTTPS 网站 |

远程端口须符合服务端的端口限制（若设置了 `allowPorts`），且不能与同一服务器上其他已启用的同协议映射冲突。

## 安全与数据存储

- Token 使用 macOS 钥匙串保存；应用启动 `frpc` 时通过标准输入传递，不放入进程参数。
- 服务器、隧道和 CA 文件路径保存在 `~/Library/Application Support/FRPLink/servers.json`。CA 证书由用户自行提供，应用仅保存所选路径。
- `frpc` 运行所需的临时配置位于权限受限的临时目录，包含连接参数但不包含 Token；应用退出时清理该目录。
- 运行日志最多保留本次运行期间最近 300 条，只在内存中显示，应用退出后清空。
- 应用不会替你配置服务器防火墙、DNS、TLS 证书或 `frps`；公网暴露的服务应使用强 Token、受控端口和适当的访问控制。

## 构建与检查

### 环境要求

- Apple Silicon Mac
- macOS 13 或更新版本
- Xcode Command Line Tools（提供 `swiftc`、`codesign` 等工具）

项目已经包含官方 `frpc` v0.72.1 ARM64 二进制，无需在构建时下载 FRP 依赖。

### 构建应用与安装包

```sh
bash Scripts/build.sh
```

生成：`dist/FRP Link.app` 和 `dist/FRP-Link-<版本号>-Apple-Silicon.zip`。ZIP 内包含已签名的 Apple Silicon 应用。

### 运行核心检查

```sh
bash Scripts/test-core.sh
```

## 项目结构

```text
Demo/                      可自定义本地端口的 HTTP 穿透测试页
Resources/                 应用图标和 Info.plist
Scripts/build.sh           构建并 ad-hoc 签名 macOS 应用
Scripts/test-core.sh       核心配置、校验、状态和持久化检查
Sources/FRPLink/           SwiftUI 界面、控制器与 FRP 进程管理
Tests/Core/                核心检查入口
Vendor/frp-0.72.1/         官方 frpc ARM64 二进制及 Apache-2.0 许可证
```

## 许可证与上游项目

FRP Link 当前未附加独立的项目许可证。随项目分发的 FRP 客户端来自 [fatedier/frp](https://github.com/fatedier/frp)，其许可证见 [`Vendor/frp-0.72.1/LICENSE`](Vendor/frp-0.72.1/LICENSE)；FRP 上游项目采用 Apache License 2.0。请在重新分发前阅读上游许可证，并为 FRP Link 代码选择并添加合适的许可证。
