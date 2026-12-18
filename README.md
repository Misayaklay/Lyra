# Mac 悬浮歌词 Lyra · Apple Music 与网易云音乐桌面歌词

<img src="Lyra.png" width="86" align="right" alt="Lyra 应用图标">

Lyra 在 Mac 桌面上只显示正在唱的一句歌词。把它拖到屏幕任意位置，长句会按你设置的字号滚动，间奏时保留上一句。按 **⌃⌥L** 随时隐藏或显示。

Floating lyrics for macOS · Apple Music & NetEase Cloud Music · Menu bar playback controls · Per-app volume shortcuts

**v1.21.8 安装包下载次数**　[![DMG 下载次数](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.8/Lyra-1.21.8-macOS-universal.dmg?displayAssetName=false&label=DMG)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.8) [![ZIP 下载次数](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.8/Lyra-1.21.8-macOS-universal.zip?displayAssetName=false&label=ZIP)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.8)

**[下载 DMG](https://github.com/Misayaklay/Lyra/releases/download/v1.21.8/Lyra-1.21.8-macOS-universal.dmg) · [下载最新版](https://github.com/Misayaklay/Lyra/releases/latest) · [使用指南](docs/GUIDE.md) · [构建与测试](CONTRIBUTING.md) · [问题反馈](https://github.com/Misayaklay/Lyra/issues)**

**macOS 14+ · Apple 芯片与 Intel 通用版 · MIT 开源**　[查看 1.21.8 更新记录](CHANGELOG.md)

<img src="Preview.png" width="800" alt="Mac 悬浮歌词预览，周杰伦《晴天》里的「故事的小黄花」">

歌词示例选自周杰伦《晴天》 · 故事的小黄花

## 1.21.8 更新

菜单栏换用透明底的单色手写 L，去掉方形底板和阴影，缩小时笔画更清晰。macOS 会根据菜单栏背景自动调整图标明暗。

<img src="docs/MenuBar.png" width="240" alt="Lyra 菜单栏图标在浅色与深色背景下的尺寸预览">

## 菜单栏与外观

<img src="Design/MacStudy/Day.png" width="84" alt="月白"><img src="Design/MacStudy/Night.png" width="84" alt="午夜">

应用图标保留月白和午夜两版，访达默认显示月白。左键点击菜单栏的 L 打开播放卡片，点右上角设备名即可切换输出，调节受支持的 AirPods 聆听模式。右键打开歌词设置，可调透明度、一键水平居中，或为锁定歌词设置快捷键。

## 快速上手

1. [安装 Lyra](#安装)，打开 Apple Music 播放歌曲，允许 Lyra 控制「音乐」。网易云音乐用户请先安装下方的 `media-control`。
2. 拖动歌词调整位置。按住 ⌘ 右键点歌词，或右键点菜单栏 Lyra 图标，即可选择或导入字体、设置字号、框宽、框高、渐变与淡入淡出。
3. 左键点菜单栏 Lyra 图标，查看音乐和视频。要独立调整某个应用的音量，可在播放时[绑定 Control + 数字 + 音量键](docs/GUIDE.md#分应用音量快捷键)。

<img src="Appearance.png" alt="Lyra 设置面板，顶部可直接打开快捷键菜单，下方可调节字号、框宽、框高和淡入淡出时间" width="362">

*上图为设置面板。播放时桌面只显示一行文字，背景透明。*

## 菜单栏播放控制

<img src="MediaList.png" alt="Apple Music 和 Edge 分别调节音量" width="328"> <img src="NowPlaying.png" alt="单个播放器的进度和音量控制" width="328">

左键点菜单栏 Lyra 图标即可查看播放器。只有一个来源时可拖动进度条，多个来源同时出现时可逐行调节音量或静音。右键点图标打开歌词设置。浏览器按应用调节，同一浏览器的所有标签页共用音量。[了解兼容性与权限](docs/GUIDE.md#分应用音量)

## 播放时会发生什么

- **位置固定**。拖动歌词即可定位。短句居中，长句按所选字号横向滚动，换句不会改变窗口宽度。
- **跟随进度**。切句先淡出再淡入，间奏保留上一句。切换播放器时，Lyra 跟随新开始播放或换歌的一方。
- **按壁纸配色**。可选阴影、柔光、描边、双色渐变或跟唱。跟唱按整句进度点亮文字。渐变支持八个方向。
- **保留控制权**。可自定歌词、设置及分应用音量快捷键，锁定歌词位置后仍可用右键组合打开设置，按曲目校准时间，或导入本地 LRC。

## 安装

需要 **macOS 14 或更高版本**。通用版包含 Apple 芯片和 Intel 两种架构。

> 从浮词升级时，请先退出浮词，再安装 Lyra。两者共用设置和歌词缓存，请勿同时运行。更名后，macOS 可能要求重新授权。请在登录项中确认自启动状态。

1. 打开 [Releases](https://github.com/Misayaklay/Lyra/releases/latest)，在发布说明或 **Assets** 中选择以 `.dmg` 结尾的安装包，也可下载 Lyra 的 `.zip` 备用包。GitHub 自动生成的 Source code 压缩包只含源码。
2. 双击 DMG，将「Lyra.app」拖到映像内的「Applications（应用程序）」快捷方式。复制完成后弹出映像，从访达的「应用程序」打开 Lyra。若使用 ZIP，先解压再将应用拖入同一目录。升级前请从设置面板的齿轮菜单退出旧版，避免在个人目录 `~/Applications` 和系统目录 `/Applications` 各留一份。
3. 左键点菜单栏 Lyra 图标打开播放卡片，右键打开歌词设置。首次连接系统「音乐」时允许自动化访问，然后播放歌曲。前奏或没有匹配歌词时桌面会保持空白。

**从旧版升级**　1.16.8 起，官方 Mac 发布包统一使用固定自签名证书。首次从临时签名版升级时，macOS 可能要求重新授权。如果组合媒体键失效，请在「系统设置 → 隐私与安全性 → 辅助功能」移除旧 Lyra，再添加「应用程序」里的 Lyra。已有快捷键绑定会保留。后续使用相同签名更新，通常无需重复操作。[签名与授权说明](docs/GUIDE.md#签名与升级)

**下载校验**　此版本未经 Apple 公证。macOS 可能拦截从网络下载的应用。下载同名的 `.dmg.sha256` 文件后，在下载目录执行 `shasum -a 256 -c Lyra-1.21.8-macOS-universal.dmg.sha256` 核对映像。ZIP 请用 `SHA256SUMS.txt` 校验。如果系统阻止打开，建议检查源码并[在本机编译](CONTRIBUTING.md)。校验和只用于检查文件是否一致。

**仅使用 Apple Music 歌词无需额外安装依赖。** 如需网易云音乐或系统「正在播放」卡片（浏览器视频、播客等），请通过 [Homebrew](https://brew.sh/) 安装 [media-control](https://github.com/ungive/media-control)，然后重启 Lyra 并播放一首歌。

```sh
brew install media-control
```

## 常用操作

| 操作 | 默认方式 |
| --- | --- |
| 显示或隐藏歌词 | ⌃ Control + ⌥ Option + L |
| 播放控制 | 左键点击菜单栏 Lyra 图标，同时显示音乐、视频等多个会话。只剩一个时可拖动进度条 |
| 分应用音量 | 左键点菜单栏 Lyra 图标，拖动各行滑块，点喇叭静音或恢复。Apple Music 直接控制播放器，其他应用需 macOS 14.2 及以上和系统音频录制权限，同一浏览器的标签页共用音量。详见[音量说明](docs/GUIDE.md#分应用音量) |
| 打开设置 | 右键点击菜单栏 Lyra 图标或点播放卡片右上角的波形按钮，或按住 ⌘ 右键点歌词 |
| 播放与音量快捷键 | 设置面板顶部「快捷键」→ [选择应用](docs/GUIDE.md#分应用音量快捷键)，播放时绑定应用，按住 Control 和编号搭配播放、切歌或音量键，也可单独录入快捷键。Apple Music 可直接控制，其他播放器须为系统当前播放目标才能暂停或切歌 |
| 更换快捷键或右键组合 | 设置面板顶部「快捷键」。设置窗口的全局快捷键默认未绑定 |
| 选择字体 | 预览下方选择系统字体或导入字体文件。齿轮菜单可还原默认字体、颜色与特效 |
| 设置字号、框宽、框高、淡入、淡出和透明度 | 点「显示」展开或收起。拖动滑块或直接输入数字，回车确认。时长可设为 0–1000 毫秒 |
| 改变渐变 | 选择「渐变」，分别设置起点和终点，点箭头选方向 |
| 解锁、重置位置或登录自启 | 右键菜单栏 Lyra 图标 → 齿轮 |
| 纠正歌词 | 齿轮 → 本曲时间校准，或在没有 Apple 官方歌词时导入 LRC |

## 歌词来源与隐私

Apple Music 优先使用「音乐」已在本机加载的同步歌词，其次读取导入的 LRC，再尝试 LRCLIB。可在「音乐」里打开歌词面板帮助载入。Lyra 只读查询本机缓存，依赖未公开的缓存格式，无法保证每首歌都能取得官方歌词。

网易云曲目先尝试导入的 LRC 和网易云歌词，再尝试 LRCLIB。网易云同步依赖 macOS 的播放信息，播放器未提供进度时无法同步。

Lyra 支持向 QQ 音乐和酷狗各自查询同步歌词，并尝试从 Spotify、汽水音乐的歌词面板跟随当前行。详见[第三方播放器说明](docs/GUIDE.md#第三方音乐客户端)。

在线查询会把歌名和歌手发送给相应服务。可在设置面板分别关闭网易云查询和 LRCLIB，继续使用本地数据。安装包不含曲库、歌词缓存或账号信息。详见[数据位置及限制](docs/GUIDE.md#数据和限制)。

## 常见问题

**菜单栏有 Lyra 图标，桌面没有歌词？** 先确认歌词未隐藏，在设置面板查看当前播放器和匹配状态。检查自动化权限、网易云依赖或歌曲是否有同步时间轴。窗口移出屏幕时选择「移回屏幕底部」。

**如何卸载？** 关闭「登录时自动启动」，从设置面板的齿轮菜单退出 Lyra，再将应用移至废纸篓。卸载应用会保留导入的歌词和偏好。清理本地数据前请备份需要的副本。

## 许可证与致谢

项目代码采用 [MIT 许可证](LICENSE)。感谢 [LRCLIB](https://lrclib.net/) 和 [media-control](https://github.com/ungive/media-control)。Lyra 是独立项目，与 Apple、网易无隶属关系。第三方软件、服务、音乐和歌词遵循各自的许可及使用条款。
