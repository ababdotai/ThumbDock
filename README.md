<h1 align="center">
  <img src="docs/media/icon.png" width="60" height="60" align="absmiddle" alt="">
  ThumbDock&nbsp;
  <a href="https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip"><img src="docs/media/download.svg" width="172" height="46" align="absmiddle" alt="下载最新版 ThumbDock.zip"></a>
</h1>

<p align="center">
  <strong>把触控板放到屏幕下角。</strong> 单手翻页、拖文件、语音输入，左右手都能用。<br>
  触屏 Mac · Apple 芯片 · macOS 27 或更高版本
</p>

<a href="https://github.com/ababdotai/ThumbDock/raw/refs/heads/main/docs/media/thumbdock-demo.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/poster.png">
    <img src="docs/media/demo.webp" width="940" alt="从右下角滑出翻页面板，读完 ChatGPT 的建议，切回 Codex，移动指针选中输入框，按住麦克风口述要求，轻点回车发送。">
  </picture>
</a>

<p align="center">
  <a href="https://github.com/ababdotai/ThumbDock/raw/refs/heads/main/docs/media/thumbdock-demo.mp4">下载 20 秒高清演示（MP4）</a> ·
  <a href="https://github.com/ababdotai/ThumbDock/releases/latest">更新说明与校验值</a>
</p>

*ThumbDock 面板实录。ChatGPT 和 Codex 为本地示例，触点与语音转写为模拟。*

## 第一次使用

1. 解压 [ThumbDock.zip](https://github.com/ababdotai/ThumbDock/releases/latest/download/ThumbDock.zip)，把 **ThumbDock.app** 拖进「应用程序」并打开。
2. 点菜单栏的手指图标，选「练习手势」。试着把文稿拖进文件夹，这一步无需授权。
3. 要控制其他应用，先结束练习。点菜单栏里的「需要辅助功能权限…」，把浮窗里的 ThumbDock 拖进允许列表并开启。若出现重启倒计时，等它重新打开即可。

当前版本使用临时签名，未经 Apple 公证。如果 macOS 阻止首次打开，请先核对来源和校验值，再参考 [Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

## 从左下角或右下角开始

| 想做什么 | 拇指怎么动 |
| --- | --- |
| 读长回答 | 从手指图标向屏幕中央横滑。点「下一页」，或在「连续滚动」区上滑并按住，松手即停。 |
| 切回上一个应用 | 收起面板，从手指图标向上滑。 |
| 操作指针 | 轻点手指图标打开触控板。滑动移指针，轻点一下是单击，长按再滑动就能拖移。双指轻点是右键。 |
| 语音输入 | 选中输入框，按住麦克风说话，松手结束。检查文字后，可点触控板底部的「回车」。 |

默认方案适用于按住 **Fn** 说话的微信输入法用户。用其他输入法时，在「设置 → 语音」里匹配它的快捷键和触发方式。ThumbDock 只发送按键，录音和转写由输入法负责。

在「设置 → 通用」里可以换边、调整面板大小和透明度。指针太飘时，试试把速度调到 0.9 倍，加速调到 20%。

[完整手势与使用指南](docs/guide.md) · [构建、测试与发布](docs/development.md)
