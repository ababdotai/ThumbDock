<h1 align="center">
  <img src="docs/media/icon.png" width="60" height="60" align="absmiddle" alt="">
  ThumbDock
</h1>

<p align="center">
  <a href="https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip" title="下载最新版 ThumbDock.zip"><img src="docs/media/use-it-now-zh-CN.svg" width="172" height="46" alt="立即使用！"></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong><br><br>
  <strong>把触控板放到屏幕下角。</strong> 单手翻页、拖文件、语音输入，左右手都能用。<br>
  触屏 Mac · Apple 芯片 · macOS 27 或更高版本
</p>

<a href="https://github.com/ababdotai/ThumbDock/releases/download/v0.9.1/ThumbDock-zh-CN.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/poster-zh-CN.png">
    <img src="docs/media/demo-zh-CN.webp" width="940" alt="猫爪用 ThumbDock 在 ChatGPT 翻页，切回 Codex 滚动查看改动，再用语音输入需求。">
  </picture>
</a>

<p align="center">
  <a href="https://github.com/ababdotai/ThumbDock/releases/download/v0.9.1/ThumbDock-zh-CN.mp4"><strong>下载中文有声演示</strong>（41 秒 · 1080p MP4）</a> ·
  <a href="https://github.com/ababdotai/ThumbDock/releases/latest">更新说明与校验值</a>
</p>

猫咪用一只爪，你只要一根拇指。读完 ChatGPT 的建议，切回 Codex，滚动查看改动，再说出下一步需求。

<sub>视频在示例 Mac 桌面上展示实录的 ThumbDock 面板。对话、触点和语音输入为模拟演示，旁白和配乐由 AI 生成。</sub>

## 第一次使用

1. [下载最新版 ThumbDock.zip](https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip)，解压后把 **ThumbDock.app** 拖进「应用程序」并打开。
2. 点菜单栏的手指图标，选「练习手势」。试着把文稿拖进文件夹，这一步无需授权。
3. 要控制其他应用，先结束练习。若菜单栏显示「需要辅助功能权限…」，点它，将浮窗里的 ThumbDock 拖进系统允许列表并开启。若出现重启倒计时，等它重新打开即可。

当前版本使用临时签名，未经 Apple 公证。如果 macOS 阻止首次打开，请先核对来源和校验值，再参考 [Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

## 从左下角或右下角开始

| 想做什么 | 拇指怎么动 |
| --- | --- |
| 读长回答 | 从手指图标向屏幕中央横滑。点「下一页」，或在「连续滚动」区上滑并按住，松手即停。 |
| 切回上一个应用 | 收起面板，从手指图标向上滑。 |
| 触控板滚动 | 沿侧边竖条上下滑动。轻点「滚动」切换到全板滚动，再点「指针」恢复移动指针。 |
| 操作指针 | 轻点手指图标打开触控板。滑动移指针，轻点一下是单击，长按再滑动就能拖移。双指轻点是右键。 |
| 语音输入 | 选中输入框，按住麦克风说话，松手结束。检查文字后，可点触控板底部的「回车」。 |

默认方案适用于按住 **Fn** 说话的微信输入法用户。用其他输入法时，可在「设置 → 语音」里匹配快捷键和触发方式。ThumbDock 只发送按键，录音和转写由输入法负责。

界面默认跟随系统，可在「设置 → 通用 → 语言」切换简体中文和 English。通用页也能换边、调整大小和透明度。鼠标移到入口或面板标题栏，指针变成手形时即可拖动。用触屏移动入口时，先长按手指图标。在「自定义按钮…」中拖动换位、轻点隐藏或显示。

[完整手势与使用指南](docs/guide.md) · [构建、测试与发布](docs/development.md)
