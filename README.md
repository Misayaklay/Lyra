# 浮词 FuCi

让当前唱到的那一句留在桌面上。浮词是一款用 Swift 和 AppKit 编写的 macOS 菜单栏应用，支持 Apple Music、系统「音乐」中的本地曲目和网易云音乐 Mac 客户端。

**[下载 DMG](https://raw.githubusercontent.com/Misayaklay/FuCi/d60d2a84aa10a36fe9f3957646fa3d492a4d484a/FuCi-1.9.0-macOS-universal.dmg) · [下载最新版](https://github.com/Misayaklay/FuCi/releases/latest) · [使用指南](docs/GUIDE.md) · [构建与测试](CONTRIBUTING.md) · [问题反馈](https://github.com/Misayaklay/FuCi/issues)**

<img src="Appearance.png" alt="浮词设置面板，示例为蓝粉双色渐变、30 磅字号与 730 点框宽" width="362">

*上图为设置面板。播放时桌面只显示一行文字，背景透明。*

## 播放时会发生什么

- **位置固定**。拖动歌词即可定位。短句居中，长句按所选字号横向滚动，换句不会改变窗口宽度。
- **跟随进度**。切句先淡出再淡入，间奏保留上一句。切换播放器时，浮词跟随新开始播放或换歌的一方。
- **按壁纸配色**。可选阴影、柔光、描边、双色渐变或跟唱。跟唱按整句进度点亮文字。渐变支持八个方向。
- **保留控制权**。可自定两组全局快捷键，锁定位置并穿透鼠标，按曲目校准时间，或导入本地 LRC。

## 安装

需要 **macOS 14 或更高版本**。通用版包含 Apple 芯片和 Intel 两种架构。

1. 打开 [Releases](https://github.com/Misayaklay/FuCi/releases/latest)，点击发布说明中的 **DMG** 下载链接。另提供 ZIP 备用包。GitHub 自动生成的 Source code 压缩包只含源码。
2. 双击 DMG，将「浮词.app」拖到映像内的「Applications（应用程序）」快捷方式。复制完成后弹出映像，从访达的「应用程序」打开浮词。若使用 ZIP，先解压再将应用拖入同一目录。升级前请从齿轮菜单退出旧版，避免在个人目录 `~/Applications` 和系统目录 `/Applications` 各留一份。
3. 单击菜单栏音符打开设置。首次连接系统「音乐」时允许自动化访问，然后播放歌曲。前奏或没有匹配歌词时桌面会保持空白。

发布包使用本地临时签名，未经 Apple 公证。macOS 可能拦截从网络下载的应用。下载同名的 `.dmg.sha256` 文件后，在下载目录执行 `shasum -a 256 -c FuCi-1.9.0-macOS-universal.dmg.sha256` 核对映像。ZIP 请用 `SHA256SUMS.txt` 校验。如果系统阻止打开，建议检查源码并[在本机编译](CONTRIBUTING.md)。校验和只用于检查文件是否一致。

**仅使用 Apple Music 无需额外安装依赖。** 网易云音乐用户需先通过 [Homebrew](https://brew.sh/) 安装 [media-control](https://github.com/ungive/media-control)，然后重启浮词并播放一首歌。

```sh
brew install media-control
```

## 常用操作

| 操作 | 默认方式 |
| --- | --- |
| 显示或隐藏歌词 | ⌃ Control + ⌥ Option + L |
| 打开设置 | 点击菜单栏音符，或按住 ⌘ 右键点歌词 |
| 更换快捷键或右键组合 | 齿轮 → 快捷键。设置窗口的全局快捷键默认未绑定 |
| 设置字号、框宽、淡入和淡出 | 拖动滑块或直接输入数字，回车确认。时长可设为 0–1000 毫秒 |
| 改变渐变 | 选择「渐变」，分别设置起点和终点，点箭头选方向 |
| 解锁、重置位置或登录自启 | 打开菜单栏音符 → 齿轮 |
| 纠正歌词 | 齿轮 → 本曲时间校准，或在没有 Apple 官方歌词时导入 LRC |

## 歌词来源与隐私

Apple Music 优先使用「音乐」已在本机加载的同步歌词，其次读取导入的 LRC，再尝试 LRCLIB。可在「音乐」里打开歌词面板帮助载入。浮词只读查询本机缓存，依赖未公开的缓存格式，无法保证每首歌都能取得官方歌词。

网易云曲目先尝试导入的 LRC 和网易云歌词，再尝试 LRCLIB。网易云同步依赖 macOS 的播放信息，播放器未提供进度时无法同步。

在线查询会把歌名和歌手发送给相应服务。可在齿轮菜单分别关闭网易云查询和 LRCLIB，继续使用本地数据。安装包不含曲库、歌词缓存或账号信息。详见[数据位置及限制](docs/GUIDE.md#数据和限制)。

## 常见问题

**菜单栏有音符，桌面没有歌词？** 先确认歌词未隐藏，在齿轮菜单查看当前播放器和匹配状态。检查自动化权限、网易云依赖或歌曲是否有同步时间轴。窗口移出屏幕时选择「移回屏幕底部」。

**如何卸载？** 关闭「登录时自动启动」，从齿轮菜单退出浮词，再将应用移至废纸篓。卸载应用会保留导入的歌词和偏好。清理本地数据前请备份需要的副本。

## 许可证与致谢

项目代码采用 [MIT 许可证](LICENSE)。感谢 [LRCLIB](https://lrclib.net/) 和 [media-control](https://github.com/ungive/media-control)。浮词是独立项目，与 Apple、网易无隶属关系。第三方软件、服务、音乐和歌词遵循各自的许可及使用条款。
