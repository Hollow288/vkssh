# vkssh

vkssh 是跨平台 SSH 和 SFTP 客户端。自部署的加密同步服务已拆分到独立项目 `vkssh-service`。客户端可离线使用，连接已部署的服务时，在「设置 → 账户与同步」中填写服务地址、账户、访问令牌和独立加密口令。

## Android 安装与发布

应用内的更新按钮会下载 GitHub Release 的 APK。Android 首次可能要求允许 vkssh 安装应用，随后会显示系统安装确认。覆盖安装需要相同的应用包名和签名，以及更高的 Android 版本号。

旧版调试包如果签名和正式版不同，只有用已安装版本的原签名私钥签出的更新包才能直接覆盖安装。原私钥不可用时，请先确认云端配置已同步，并另行保存本地的主机配置和文件，再切换到固定签名的正式版。卸载会清除应用本地数据。

发布标签使用同一份私有密钥库。GitHub Actions 通过 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS` 和 `ANDROID_KEY_PASSWORD` 四个 Secrets 获取签名配置。将该证书的 SHA-256 指纹保存为仓库变量 `ANDROID_SIGNING_CERT_SHA256`。可以用 `apksigner verify --print-certs` 查看已签名 APK 的证书指纹。每次发布时提高 `pubspec.yaml` 的 Android 构建号（`version` 中 `+` 后的数字）。CI 生成的调试包使用独立应用 ID。

## 同步集成测试

Windows 下运行 `flutter test test/sync_test.dart` 需要 Node.js 和指向 `deskcore.dll` 的环境变量 `DESK_TEST_DLL`。测试默认从同级目录 `../vkssh-service` 加载服务，也可以通过 `VKSSH_SERVICE_DIR` 指定包含 `sync.cjs` 的目录。测试使用临时数据目录和随机端口。
