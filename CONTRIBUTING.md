# 构建和参与开发

安装 macOS 14 或更高版本及带有 macOS 14.2 SDK 或更新版本的 Xcode Command Line Tools。项目直接调用 Swift 编译器，无需下载 Swift 包。可选的网易云音乐支持需要 `brew install media-control`。只用 Apple Music 时可以跳过。

## 从源码运行

```sh
git clone https://github.com/Misayaklay/Lyra.git
cd Lyra
./build.sh
open dist/Lyra.app
```

如需复现特定版本，构建前切换到相应标签，例如 `git switch --detach v1.21.8`。构建脚本默认编译当前架构，`./build.sh --universal` 同时编译 arm64 和 x86_64。运行测试版前退出已安装的 Lyra。构建版本使用同一应用标识，会共享偏好与歌词缓存，重新签名后系统可能要求再次授权。

## 代码结构

| 文件 | 职责 |
| --- | --- |
| `Sources/main.swift` | 菜单栏、播放事件和歌词来源调度 |
| `Sources/Music.swift`、`Sources/NetEase.swift` | 播放器状态、切换和进度估算 |
| `Sources/AppleLyrics.swift`、`Sources/Lyrics.swift` | TTML 与 LRC 解析、时间轴和在线匹配 |
| `Sources/Overlay.swift`、`Sources/Typography.swift` | 窗口定位、滚动、切句动画和文字绘制 |
| `Sources/AppVolume.swift`、`Sources/Gain.c` | 分应用音量、Core Audio 路由和实时立体声处理。用 `./test.sh` 运行模拟音频测试 |
| `Sources/VolumeKeys.swift` | 识别按住的编号、匹配系统播放、切歌和音量键、保存绑定与显示提示 |
| `Sources/MusicVolume.swift` | 在独立队列通过 Apple Events 读写「音乐」音量 |
| `Sources/NowPlaying.swift` | 菜单栏播放卡片、封面和播放器控制 |
| `Sources/Appearance.swift` | 外观面板、预览与选色 |
| `Sources/Shortcut.swift`、`Sources/LoginItem.swift` | 全局快捷键和登录启动 |
| `Tests/Checks.swift`、`Tests/Icon.swift` | 验证程序与应用图标绘制源码 |

## 测试

在 Mac 图形会话中运行 `./test.sh --lock` 验证锁定、换句、右键组合与解锁，再运行 `./test.sh --appearance` 检查八个渐变方向的图标、选中状态和偏好保存。

```sh
./test.sh
./test.sh --card
./test.sh --appearance
./test.sh --render
./test.sh --shortcut
```

`--shortcut` 使用临时偏好验证空列表、编号绑定和恢复、冲突、长按、静音与慢速写入。测试不会向系统发送实体音量键。发布前还应在授权后的 Mac 上手动验证音量变化、切换应用和解除绑定。

第一项是离线测试。其余四项需在已登录的 macOS 桌面运行，会短暂显示测试窗口、调用选色盘或注册测试快捷键。`--render` 会重新生成 Preview.png。登录启动使用模拟服务测试。可选的 `./test.sh --online` 和 `./test.sh --netease` 会向外部服务查询示例曲目。

## 打包

菜单栏图标由 `Sources/LyraMark.swift` 的 `menuIcon()` 绘制。保留 `isTemplate = true`，并检查浅色、深色菜单栏及选中状态。只修改菜单栏时，重新构建应用即可。应用图标源文件位于 `Design/MacStudy/Day.png` 和 `Night.png`，修改后运行 `./generate-icon.sh` 重新生成 `Lyra.icns`、`LyraDark.icns` 和首页预览 `Lyra.png`。保留 `local.fuci.lyrics` 应用标识可沿用旧版设置。

1. 核对 Info.plist 版本与构建号，更新 CHANGELOG.md，完成离线测试和界面测试。
2. 执行 `./package.sh`。脚本单独构建 `.build/public/Lyra.app`，使用 `sign-build.sh` 固定的官方发布证书签名、核对架构和压缩包，生成 `dist/Lyra-<版本>-macOS-universal.zip` 和 `dist/SHA256SUMS.txt`，再调用 `./make-dmg.sh` 创建包含应用和 /Applications 快捷方式的 DMG 及同名 .sha256 文件。
3. 在 dist 中运行 `shasum -a 256 -c SHA256SUMS.txt`。另用 `shasum -a 256 -c Lyra-<版本>-macOS-universal.dmg.sha256` 校验 DMG（请替换版本号）。挂载映像或解压 ZIP 至空目录，确认签名、启动、快捷键以及两种播放器的行为。发布说明应注明测试环境、签名状态和未验证项目。
4. 将版本标签指向对应提交，将 DMG、ZIP、同名的 .dmg.sha256 和 SHA256SUMS.txt 上传到同一 GitHub Release 的 Assets。核对四个附件的 SHA-256，再将发布说明和 README 的下载链接改为对应的 `releases/download/<标签>/<文件名>` 地址。同步更新 README 两枚徽章的标签与完整文件名。勿提交本机偏好、缓存、原始歌词或个人日志。

### 查看下载次数

首页徽章按版本分别显示 DMG 和 ZIP 的下载次数，可能有缓存。打开 [GitHub 最新发布数据](https://api.github.com/repos/Misayaklay/Lyra/releases/latest)，在 `assets` 中按文件名查看 `download_count`。安装包合计只加 DMG 和 ZIP，排除校验文件。重复下载也会计数，无法据此确定独立用户数或安装量。改用 GitHub Release 附件之前的旧直链下载不在统计内。

已安装 GitHub CLI 时，可按版本汇总所有正式版安装包的下载次数。

```sh
gh api --paginate 'repos/Misayaklay/Lyra/releases?per_page=100' --jq '.[] | select(.draft == false and .prerelease == false) | [.tag_name, ([.assets[] | select(.name | endswith(".dmg") or endswith(".zip")) | .download_count] | add // 0)] | @tsv'
```

## 提交反馈与变更

请附 macOS 版本、芯片架构、Lyra 和播放器版本、复现步骤、预期及实际行为。涉及网易云时注明 media-control 版本。截图请遮挡账户信息。解析问题请提供自写的最短时间轴示例。提交改动时请说明运行过哪些测试，并为修复的问题增加回归用例。

## 本机更新与授权

本机开发可先运行一次 `./setup-local-signing.sh`，再使用 `./build.sh --universal`。脚本创建十年期的本地代码签名身份，将私钥以不可导出方式保存到登录钥匙串，仅把证书指纹写入 `~/Library/Application Support/Lyra/Signing/identity`。不修改系统信任。仅在确认来源可信的代码上执行签名。

首次从临时签名切换时，可能需要在「系统设置 → 隐私与安全性 → 辅助功能」重新添加「应用程序」中的 Lyra。以后保留证书和配置，始终使用构建成功的 `dist/Lyra.app` 更新同一路径。身份缺失时不要直接覆盖安装。可用 `codesign -d -r- /Applications/Lyra.app` 和 `codesign -d -r- dist/Lyra.app` 比对指定要求。

官方发布脚本仅在拥有指定私钥的发布机上可用。开发者可用 `./build.sh --universal` 自行构建，无需官方私钥。请勿将私钥或钥匙串上传到 GitHub。自行生成的证书和官方包签名不同，请勿交替安装。更换证书、重置隐私权限或更换电脑后可能需要重新授权。
