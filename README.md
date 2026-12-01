# EzNote

一个轻量的 macOS 便签应用，灵感来自 [Tot](https://tot.rocks)：7 张彩色便签，实时所见即所得的 Markdown 编辑，可悬浮在其他窗口之上。

## 功能

- **7 张彩色便签**，⌘1 – ⌘7 快速切换，内容自动保存
- 鼠标悬停在顶部圆点上预览便签开头；拖动圆点可交换两张便签的内容（颜色位置不变）
- **所见即所得 Markdown**（类似 Typora）：标题、粗体、斜体、删除线、行内代码、代码块、引用、列表、任务列表、链接、表格
- **选中文字弹出格式工具栏**：加粗 / 斜体 / 下划线 / 文字颜色 / 高亮
- **列表 Tab 缩进**，最多三层
- **⌘V 粘贴图片**
- **左侧目录**：按标题生成，点击跳转，宽度可拖动
- **导出为 Markdown**，默认保存到「文稿/EzNote」，可选导出后清空便签
- **窗口悬浮**，悬浮时可调透明度
- **全局快捷键 ⌥⌘N** 随时呼出 / 隐藏
- 菜单栏图标，可隐藏 Dock 图标
- 浅色 / 深色 / 跟随系统，文字颜色随外观自动适配
- 窗口激活时显示与便签同色的流光边框
- 首次启动有新手教程，之后可从菜单栏图标或「便签」菜单再次打开
- 自动检查更新，一键下载安装并重启（菜单栏图标里可关闭）

## 安装

支持 macOS 14 及以上，Apple 芯片和 Intel Mac 均可运行。

### 1. 下载并拖入「应用程序」

到 [Releases](https://github.com/chen-yy20/eznote/releases/latest) 下载 `EzNote-x.y.z.dmg`，双击打开，会看到下面的窗口。用鼠标按住左边的 **EzNote** 图标，拖到右边的 **Applications** 文件夹上松开。

![DMG 安装窗口](docs/dmg-window.png)

拖完后可以推出 DMG（在访达侧边栏点 ⏏），然后从「启动台」或「应用程序」文件夹打开 EzNote。请不要直接在 DMG 窗口里双击运行。

### 2. 首次打开时放行

EzNote 是个人开发的免费软件，没有向 Apple 付费公证，所以第一次打开时 macOS 会弹出 **「未打开 EzNote」**（旧版系统显示「无法验证开发者」）。这是正常现象，放行一次以后就不会再提示。

**方法 A：系统设置（推荐）**

1. 在弹窗里点 **完成**。不要点「移到废纸篓」。
2. 打开 **系统设置 → 隐私与安全性**，滚动到页面最下方的「安全性」部分。
3. 能看到一行「已阻止使用 EzNote，因为它来自身份不明的开发者」，点旁边的 **仍要打开**。
4. 输入开机密码或用触控 ID 确认。再次弹窗时点 **仍要打开**。

「仍要打开」按钮只在尝试打开 EzNote 之后大约一小时内显示。如果没看到，先再双击一次 EzNote，然后回到这个页面。

**方法 B：终端命令**

打开「终端」（启动台 → 其他 → 终端），粘贴下面这行并回车，然后正常打开 EzNote：

```bash
xattr -cr /Applications/EzNote.app
```

这条命令的作用是去掉系统给下载文件加的“来自互联网”标记。

> macOS 15 起，旧的「右键 → 打开」方法已经不能绕过这个提示，请用上面的方法。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| ⌥⌘N | 全局呼出 / 隐藏 EzNote |
| ⌘1 – ⌘7 | 切换便签 |
| ⌃⌘S | 显示 / 隐藏目录 |
| ⇧⌘E | 导出为 Markdown |
| ⇧⌘F | 窗口悬浮开关 |
| Tab / ⇧Tab | 列表缩进 / 取消缩进 |

## 数据位置

便签以 Markdown 文件保存在 `~/Library/Application Support/EzNote/`（`note-1.md` … `note-7.md`），粘贴的图片在同目录的 `assets/` 下。

## 从源码构建

只需要 Xcode 命令行工具（`xcode-select --install`），不需要完整的 Xcode。

```bash
./scripts/build_app.sh            # 生成 build/EzNote.app（通用二进制）
./scripts/build_app.sh --install  # 同时安装到 /Applications
./scripts/make_dmg.sh             # 生成 build/EzNote-<版本>.dmg
VERSION=0.2.0 ./scripts/make_dmg.sh
```

图标由 `scripts/make_icon.swift` 绘制：`swift scripts/make_icon.swift Resources/AppIcon.icns`。DMG 窗口的背景由 `scripts/make_dmg_background.swift` 绘制，窗口里附带的说明文件是 `scripts/dmg_readme.txt`。打包时需要允许终端控制「访达」，用来摆放图标位置。

## 许可证

[MIT](LICENSE)
