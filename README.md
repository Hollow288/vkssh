# vkssh

vkssh 是跨平台 SSH 和 SFTP 客户端。自部署的加密同步服务已拆分到独立项目 `vkssh-service`。客户端可离线使用，连接已部署的服务时，在「设置 → 账户与同步」中填写服务地址、账户、访问令牌和独立加密口令。

## 同步集成测试

Windows 下运行 `flutter test test/sync_test.dart` 需要 Node.js 和指向 `deskcore.dll` 的环境变量 `DESK_TEST_DLL`。测试默认从同级目录 `../vkssh-service` 加载服务，也可以通过 `VKSSH_SERVICE_DIR` 指定包含 `sync.cjs` 的目录。测试使用临时数据目录和随机端口。
