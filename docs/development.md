# 构建与发布 ThumbDock

[返回首页](../README.md) · [使用指南](guide.md)

## 构建与测试

构建使用带 macOS 27.3 SDK 和 Swift Testing 的 Xcode 或 Command Line Tools，运行最低版本为 macOS 27。在工程目录运行以下命令。

```sh
swift test
./build.sh
dist/ThumbDock.app/Contents/MacOS/ThumbDock --self-test
open dist/ThumbDock.app
```

- `./build.sh` 可以接收输出目录，已有应用时请另选目录。默认使用本机临时签名，重新构建可能需要重新添加授权。若已有正式的代码签名身份，可通过环境变量 `THUMBDOCK_SIGN_IDENTITY` 指定并在各版本沿用。图标用 `swift Tools/MakeIcon.swift` 重建。
- `Sources/ThumbCore` 负责手势识别、惯性滚动、坐标换算和语音快捷键序列。`Sources/ThumbDock` 包含 AppKit 触摸、浮动面板、设置、练习与事件发送。`Tests/ThumbCoreTests` 为独立单元测试。
- `--self-test` 在图形登录会话中启动本应用的窗口，回放模拟触点和本地 AppKit 事件。Quartz 事件只在内存中检查，不实际录音或向其他应用发送输入。这些检查无法代替真人触屏手感与第三方输入法实测。
- 可用 `--self-test -interfaceLanguage en` 或 `--self-test -interfaceLanguage zh-Hans` 分别检查两种初始语言。自测还会在打开的窗口中来回切换，并核对面板、语音方案及按键释放。
- `Tools/check-local-window.sh` 编译一个独立的回归工具。它将面板生成的事件转换到进程内的 AppKit 文档，检查翻页位移、命中位置、双击计数、拖动释放、停止滚动、组合键、焦点、标准菜单定位、双指右键和回车换行。这个测试使用自己的窗口和局部坐标，不会向系统发送事件。
- 运行 `Tools/check-local-window.sh --cursor` 时，把指针停在屏幕中央的空白处。测试窗口会移到指针下方，核对系统实际显示的张手、握拳和移出恢复，以及前台焦点。此检查单独运行，不移动系统指针。后台光标使用未公开的 WindowServer 连接属性 `SetsCursorInBackground`，仅在拖动区悬停或鼠标拖动时对本进程启用。若系统不再支持，回退到 AppKit，后台可能仍显示箭头。
- `Tools/check-relaunch.sh` 创建独立的测试应用，模拟权限状态变化并实际启动同一路径的替代进程。它检查旧进程退出和单实例恢复，不修改系统权限或重启正在使用的 ThumbDock。
- 仅调试构建在自测且明确指定 `THUMBDOCK_PREVIEWS` 目录时，可以保存测试进程自己的窗口预览。发布版不包含该截图功能。

## 版本管理

版本号采用「主版本.次版本.修订版本」。只在准备发布时更新，日常提交、文档修改和本地构建沿用当前版本。

| 发布内容 | 命令 | 从 0.9.0 升级的示例 |
|---|---|---|
| 兼容的错误修复、手感调优和小幅界面改进 | `./Tools/bump-version.sh`（默认 `patch`） | 0.9.1 |
| 向后兼容的新功能 | `./Tools/bump-version.sh minor` | 0.10.0 |
| 首次发布稳定版，或稳定版之后有不兼容变更 | `./Tools/bump-version.sh major` | 1.0.0 |

脚本会同步更新主程序与验证工具的版本号，并将内部构建号加一。发布前请核对变更并运行测试。

## 发布下载包

在准备发布的提交上创建对应的 Git 标签（如 `v0.9.1`）。用以下命令把已构建的应用打包，保留应用目录和可执行权限。

```sh
codesign --verify --deep --strict dist/ThumbDock.app
ditto -c -k --keepParent dist/ThumbDock.app dist/ThumbDock.zip
shasum -a 256 dist/ThumbDock.zip
```

每个正式版都要上传名为 **`ThumbDock.zip`** 的附件。首页按钮使用 [GitHub 最新版直链](https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip)，文件名保持不变即可。可以同时提供带版本号的副本。请在发布说明中列出系统要求、签名与公证情况和 SHA-256 校验值。

发布后确认 GitHub 上的 Latest 指向新版本，再核对首页按钮实际下载的文件。

```sh
curl -fLsS https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip -o dist/latest.zip
cmp dist/ThumbDock.zip dist/latest.zip
```
