# EzNote

一个轻量的 macOS 便签应用，灵感来自 [Tot](https://tot.rocks)：7 张彩色便签，实时所见即所得的 Markdown 编辑，可悬浮在其他窗口之上。

## 功能

- **7 张彩色便签**，⌘1 – ⌘7 快速切换，内容自动保存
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

## 安装

1. 到 [Releases](https://github.com/chen-yy20/eznote/releases) 下载最新的 `EzNote-x.y.z.dmg`
2. 打开 DMG，把 **EzNote** 拖进「应用程序」
3. 首次打开：EzNote 没有经过 Apple 公证，系统会提示「无法验证开发者」。任选一种方式放行：
   - 打开「系统设置 → 隐私与安全性」，在页面下方点 **仍要打开**
   - 或在终端执行：

     ```bash
     xattr -cr /Applications/EzNote.app
     ```

支持 macOS 14 及以上，Apple 芯片和 Intel Mac 均可运行。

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

图标由 `scripts/make_icon.swift` 绘制：`swift scripts/make_icon.swift Resources/AppIcon.icns`。

## 许可证

[MIT](LICENSE)
