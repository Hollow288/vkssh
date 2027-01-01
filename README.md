<div align="center">
  <img src="assets/desk.png" width="76" alt="vkssh logo" />
  <h1>vkssh</h1>
  <p>轻快、安全、现代化的跨平台 SSH &amp; SFTP 客户端</p>
  <p>
    <strong>Windows</strong> · <strong>Android</strong> · <strong>macOS</strong>
    &nbsp;|&nbsp;
    Flutter UI + Rust 核心 &nbsp;|&nbsp; 端到端加密云同步 &nbsp;|&nbsp; MIT License
  </p>
</div>

<p align="center">
  <img src="docs/screenshots/terminal.png" alt="vkssh SSH 终端、实时服务器监控与底部联动文件面板" width="100%" />
</p>

## 简介

**vkssh** 是一款基于 **Flutter** 与 **Rust**（`russh` / `russh-sftp`）构建的跨平台 SSH 与 SFTP 客户端，兼顾桌面端的高效操作与移动端的便捷管理。

客户端支持**完全离线使用**，本地凭据与主机配置经加密库安全存储；如需在电脑与手机之间无缝同步配置，也可接入自部署的独立加密同步服务 `vkssh-service`。

---

## 核心功能

### 1. 主机管理、代理与快捷指令

- **分组与快速检索**：支持主机分组、实时搜索与卡片/列表视图切换；连接后自动识别并展示发行版图标（Ubuntu、Debian、Rocky Linux、Alpine、Arch、Fedora、Proxmox VE、Synology DSM、OpenWrt 等）。
- **多种认证与安全校验**：支持密码认证与 SSH 私钥（OpenSSH / PEM，支持密钥口令），内置 SHA-256 已知主机指纹核验，指纹变更时自动拦截连接。
- **灵活的网络代理**：支持直连、**SOCKS5**、**SOCKS4**、**HTTP CONNECT** 以及 **SSH 跳板机**，可在主机间复用或按主机单独配置。
- **快捷指令库**：支持多级文件夹管理常用命令，可在终端底部面板一键填入或直接执行，同时支持拉取和搜索远端历史命令。

<p align="center">
  <img src="docs/screenshots/hosts.png" alt="vkssh 主机管理与分组视图" width="100%" />
</p>

### 2. 现代 SSH 终端与实时状态监控

- **多标签终端体验**：支持多会话标签页、终端内搜索（`Ctrl+Shift+F`）、OSC 8 及纯文本链接点击打开、多行粘贴预览确认、字号缩放与专注模式，可自定义回滚行数（最高 50,000 行）及光标样式/闪烁行为。
- **实时服务器监控**：侧栏实时展示连接延迟、内核与运行时间、平均负载、CPU / 内存 / Swap / 磁盘使用率、上下行网络流量曲线图以及活跃进程排行。
- **底部目录联动面板**：集成远端文件浏览、快捷指令与历史记录；文件浏览支持「独立浏览」「跟随终端」「双向联动」三种目录联动模式，可拖拽调整高度或一键最大化。

### 3. 双栏 SFTP 文件管理

- **本地 ⇄ 远端与跨服务器传输**：左侧支持切换本地目录或另一台远程服务器，轻松完成上传、下载及服务器间中转传输；桌面端支持外部文件直接拖入上传，以及将远端文件拖出到系统目录下载。
- **独立 SFTP 提权（`sudo → root`）**：可在主机高级设置中按需启用独立 SFTP 身份（适配 Debian / Ubuntu 与 RHEL / Fedora 路径），支持留空按次询问或加密保存 `sudo` 密码。
- **在线预览与轻量编辑**：双击即可预览常见图片与文本文件，支持在线编辑 64 KB 以内的 UTF-8 配置文件，并提供新建目录、重命名、删除、隐藏文件切换、可编辑面包屑路径栏与传输记录队列。

<p align="center">
  <img src="docs/screenshots/sftp.png" alt="vkssh 双栏 SFTP 文件管理与传输队列" width="100%" />
</p>

### 4. 外观主题、自定义快捷键与移动端适配

- **8 套内置高对比度主题**：默认提供「晴岚靛白」，同时内置「曜石黑」「雾白」「松石暗影」「极夜蓝」「东京夜」「琥珀暖炭」「宣纸暖白」，并支持通过 JSON 导入/导出自定义配色方案（参考 [`theme-example.json`](theme-example.json)）。
- **字体与快捷键定制**：内置 `JetBrains Mono` 与 `Fira Code` 字体，可在设置中自定义全局及终端快捷键（自动避开并保护 `Ctrl+C` 等核心终端控制键）；另提供实验性冬季冰雪特效。
- **移动端优化**：Android 端提供紧凑响应式界面、虚拟修饰键栏（`Ctrl` / `Alt` / `Shift` 支持单次触发与双击/长按锁定，`Esc` / `Tab` / 方向键快捷输入），随时随地查看服务器监控与管理文件。

| 外观主题与终端预览 | Android 移动端终端 |
| :---: | :---: |
| <img src="docs/screenshots/appearance.png" alt="vkssh 外观与配色主题设置" /> | <img src="docs/screenshots/mobile.png" alt="vkssh 移动端 SSH 终端与虚拟键盘栏" width="230" /> |

---

## 跨设备同步与账户

vkssh 默认完全离线运行，不强制注册或登录账号。当您需要在多台设备（如 Windows 电脑与 Android 手机）间保持配置一致时，可连接自部署的同步服务 **`vkssh-service`**。

### 配置方式

打开 **「设置 → 账户与同步」**，填写以下四项信息即可接入：

| 配置项 | 说明 |
| --- | --- |
| **服务地址** | 已部署的 `vkssh-service` 地址（需使用 `https://`，本机调试允许 `http://localhost` / `127.0.0.1`） |
| **账户** | 在同步服务中创建的账户名 |
| **访问令牌** | 为当前设备签发的独立访问令牌（Bearer Token） |
| **加密口令** | 用于客户端本地端到端加密的独立口令（至少 12 个字符，且不可与访问令牌相同） |

| 配置登录与临时模式 | 已登录与同步状态 |
| :---: | :---: |
| <img src="docs/screenshots/sync-login.png" alt="vkssh 账户与同步登录配置页" /> | <img src="docs/screenshots/sync-connected.png" alt="vkssh 账户与同步已连接状态页" /> |

### 同步范围与安全机制

- **同步范围**：自动同步当前云端档案下的 **主机配置**、**代理配置** 与 **快捷指令**（应用界面主题、窗口状态与已知主机指纹保留在本地设备）。
- **端到端加密（零知识）**：所有配置在离开客户端前均由 Rust 核心通过独立加密口令派生密钥，并使用 **AES-256-GCM** 加密后上传；服务端仅存储密文，无法读取任何服务器密码或私钥。
- **版本冲突保护**：多设备并发修改导致版本不一致时，客户端会自动暂停自动写入，并在「账户与同步」页面提示选择 **「保留云端」** 或 **「保留本地」**，避免静默覆盖。
- **两种登录模式**：
  - **登录并同步（常规模式）**：在本机加密保存云端档案与凭据，下次启动自动校验并恢复同步；Windows 本地库密钥由系统 DPAPI 保护。
  - **临时登录（无痕模式）**：适合在公共或临时电脑上使用。数据**仅存放在内存中**，不写入本地数据库；关闭软件、手动退出登录、长时间离线超时，或设备授权被撤销时，会话立即清空并自动清理本机暂存文件。
- **实时设备授权撤销**：在线期间客户端持续监听服务端授权事件；一旦在服务端撤销某台设备的访问令牌（或手动退出常规云端登录），客户端会立即清除本机云端配置并对本地数据库执行 `VACUUM` 安全清理（Windows 下同时轮换本地 DPAPI 密钥）。

---

## 下载与更新

前往 [GitHub Releases](https://github.com/Hollow288/vkssh/releases) 下载对应平台的安装包：

- **Windows (x64)**：提供 `.msi` 安装包与便携版 `.zip`，均支持应用内检查更新并自动完成更新。
- **Android (arm64)**：提供 `.apk` 安装包，支持在应用内直接下载并唤起系统安装更新。
- **macOS (Universal)**：支持 Apple Silicon 与 Intel 通用 `.dmg` 安装包（按主版本发布）。

### Android 安装与发布说明

- 应用内的更新按钮会下载 GitHub Release 的 APK。Android 首次更新可能需要授予 vkssh「安装未知应用」权限，随后弹出系统安装确认。覆盖安装要求相同的应用包名、签名证书以及更高的 Android 版本号。
- 旧版调试包如果签名与正式版不同，仅使用原签名私钥签出的更新包才能直接覆盖安装。若原私钥不可用，请先确认云端配置已同步并自行备份本地主机配置与文件，再卸载切换为固定签名的正式版（卸载会清除本地应用数据）。
- 正式发布标签使用固定私有密钥库，GitHub Actions 通过 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD` 四个 Secrets 与仓库变量 `ANDROID_SIGNING_CERT_SHA256` 校验签名指纹（可通过 `apksigner verify --print-certs` 查看）。每次发布需递增 `pubspec.yaml` 中 `+` 后的构建号；CI 调试包使用独立应用 ID。

---

## 开发与测试

- **运行常规测试**（需先构建 Rust 核心 `cargo build --manifest-path core/Cargo.toml --release`）：

  ```powershell
  $env:DESK_TEST_DLL = "$PWD\core\target\release\deskcore.dll"
  flutter test test/views_test.dart
  ```

- **同步集成测试**：Windows 下运行 `flutter test test/sync_test.dart` 需要 Node.js 及指向 `deskcore.dll` 的环境变量 `DESK_TEST_DLL`。测试默认从同级目录 `../vkssh-service` 加载服务，也可通过 `VKSSH_SERVICE_DIR` 指定包含 `sync.cjs` 的目录（测试使用临时数据目录和随机端口）。

---

## 开源许可

本项目采用 [MIT License](LICENSE) 开源许可。
