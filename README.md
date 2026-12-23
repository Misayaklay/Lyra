<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a></p>

<h1 align="center">Lyra · Mac 悬浮歌词</h1>
<p align="center">桌面只留正在唱的一句。切歌、调音量，都在菜单栏。</p>

![Lyra · 周杰伦《晴天》· 故事的小黄花](docs/Lyra.svg)

<p align="center">
  <strong><a href="https://github.com/Misayaklay/Lyra/releases/download/v1.21.10/Lyra-1.21.10-macOS-universal.dmg">下载 Mac 版 · DMG</a></strong>　·　<a href="https://github.com/Misayaklay/Lyra/releases/download/v1.21.10/Lyra-1.21.10-macOS-universal.zip">ZIP</a>　·　<a href="https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10">更新说明</a>　·　<a href="docs/GUIDE.md">使用指南</a>
</p>
<p align="center">macOS 14+　·　Apple Silicon &amp; Intel　·　v1.21.10　·　MIT</p>

## 让歌词跟着歌走

拖动歌词到合适的位置，锁定后仍可用 **⌘ + 右键** 打开设置。长句按你选的字号滚动，间奏保留上一句。换歌、换行都不会把歌词框推回原位。

| 播放进度 | 多个应用同时发声 | 字体和配色 |
| :---: | :---: | :---: |
| <img src="NowPlaying.png" width="290" alt="晴天播放卡片与时间轴"> | <img src="MediaList.png" width="290" alt="分别调整音乐和浏览器音量"> | <img src="Appearance.png" width="290" alt="歌词字体、特效和颜色预览"> |
| 拖动进度条，歌词同步跟进 | 只调低浏览器，音乐照常播放 | 导入字体，设置渐变、透明度与淡入淡出 |

## 先播放一首歌

1. 退出旧版，打开 DMG，把 Lyra 拖进「应用程序」，从访达打开。菜单栏会出现一个手写 **L**。
2. 打开 Apple Music 播放歌曲，允许 Lyra 控制「音乐」。没有歌词时，先在「音乐」里打开歌词面板，再右键点 L 检查歌词来源。
3. 按 **⌃⌥L** 隐藏或显示歌词。左键点 L 查看播放器，点设备名切换输出、调节兼容耳机。右键点 L 可改快捷键、水平居中或设置登录启动。

> 发布包采用固定自签名，未经 Apple 公证。macOS 可能阻止打开。可[核对文件与签名](CONTRIBUTING.md#打包)或[从源码构建](CONTRIBUTING.md)。从旧签名升级时可能需要重新授权。

## 1.21.10 · 减少长时间播放时的内存占用

修复读取播放状态时临时缓冲区持续积累的问题。歌词刷新频率和快捷键不变。

## 给短音频应用绑定快捷键

以「不背单词」为例，打开应用后右键点 **L → 快捷键**。在「其他音频应用」中选它，或展开「其他运行中的应用」提前绑定。选一个空闲编号，例如 4，以后按住 **⌃4** 再按音量键即可调节。默认不分配编号。

- 全局组合媒体键需要辅助功能权限。普通快捷键可以单独录入。
- Apple Music 可直接调音量。其他应用需要 macOS 14.2+、系统音频录制权限和可识别的独立音频进程。同一浏览器的标签页共用音量。
- 能绑定不保证能暂停或切歌，这取决于播放器。详见[分应用控制](docs/GUIDE.md#分应用音量快捷键)。

## 播放器与歌词来源

Apple Music 无需额外工具。其他播放器和系统媒体卡片需要 [media-control](https://github.com/ungive/media-control)，使用 Homebrew 执行 `brew install media-control` 后重启 Lyra。

| 播放器 | 如何获取同步歌词 |
| --- | --- |
| Apple Music | 优先读取「音乐」已在本机加载的同步歌词，其次读取导入的 LRC |
| 网易云音乐、QQ 音乐、酷狗音乐 | 优先使用手动导入的 LRC，再尝试对应平台的歌词 |
| Spotify、汽水音乐 | 可尝试通过辅助功能读取打开的歌词面板。支持程度取决于客户端版本，仍属实验功能 |

没有合适的同步歌词时可选用 [LRCLIB](https://lrclib.net/)。在线匹配会向相应服务发送歌名、歌手等信息，可在「歌词来源」关闭。分应用音量在本机处理，不保存或上传音频。[兼容性与隐私](docs/GUIDE.md#数据和限制)

## 下载统计 · v1.21.10

[![DMG downloads](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.10/Lyra-1.21.10-macOS-universal.dmg?displayAssetName=false&label=DMG&color=475881)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10) [![ZIP downloads](https://img.shields.io/github/downloads/Misayaklay/Lyra/v1.21.10/Lyra-1.21.10-macOS-universal.zip?displayAssetName=false&label=ZIP&color=475881)](https://github.com/Misayaklay/Lyra/releases/tag/v1.21.10)

仅统计本版两个安装包。重复下载和自动请求可能计入，不能据此推算用户数。发布校验只读取附件摘要。[统计方法](CONTRIBUTING.md#查看下载次数)

[反馈问题](https://github.com/Misayaklay/Lyra/issues) · [版本记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md) · [MIT 许可](LICENSE)

歌词示例选自周杰伦《晴天》。Lyra 是独立项目。感谢 LRCLIB、media-control 和 [Tone](docs/Tone-LICENSE.txt)。音乐、歌词及第三方服务遵循各自的许可及条款。
