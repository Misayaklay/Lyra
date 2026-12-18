**macOS 14+ · Apple Silicon & Intel**

- 支持在发音间隙绑定应用。右键点菜单栏 L → 快捷键，在「其他音频应用」中找刚读完单词的应用，也可以在「其他运行中的应用」提前绑定。实际调音需要可识别的音频进程。
- 调整音频检查逻辑，避免把短音频之间的静默误判为调音失败。
- 新增英文首页，更新界面截图。发布流程使用 GitHub 返回的 SHA-256 校验安装包，避免自动下载影响计数。

退出旧版，打开 DMG，将 Lyra 拖入「应用程序」。ZIP 为备用包。沿用固定自签名证书，未经 Apple 公证。请用 .dmg.sha256 核对 DMG，用 SHA256SUMS.txt 核对 ZIP。

Bind apps between short sounds or before playback. See the [English README](https://github.com/Misayaklay/Lyra/blob/v1.21.9/README.en.md) for setup and permissions. Self-signed, not notarized.

已通过 Mac 回归测试、快捷键和界面测试、签名与双架构检查。未在 Intel Mac 上实机测试。