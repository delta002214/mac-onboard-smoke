# mac-onboard-smoke

macOS 接入包的安装/卸载冒烟测试（私有仓，不含任何真实密钥）。

- `templates/` 与正式包同源
- `ci/build.sh` 用一次性假钥匙组包
- `.github/workflows/smoke.yml` 在 macos-13 / macos-14 上跑：
  安装 → 独立验收（sshd 2222、命令通道 2223、口令校验）→ 卸载 → 残留检查

不测隧道（需要真实跳板机与登记），那一步单独做。
