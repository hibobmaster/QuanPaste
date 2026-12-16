# QuanPaste

**1.0.0 · macOS 14+ · Apple Silicon · MIT**

QuanPaste 是一款常驻菜单栏的 macOS 原生截图与贴图工具，支持选区/圆角窗口截图、纵向滚动长截图、富文本与图形标注、桌面贴图、离线敏感信息遮挡、本地 OCR 与条码识别，以及历史截图全文搜索。全程离线运行，无需账号、遥测或云端服务。

[更新日志](CHANGELOG.md) · [第三方许可](THIRD_PARTY_NOTICES.md) · [问题反馈](https://github.com/hibobmaster/QuanPaste/issues)

## 核心功能

- **截图与原生圆角**：自动识别窗口及子控件并保留原生透明圆角；支持活动窗口、上次选区、固定尺寸、白板模式、按住 `F5` 连续刷新、超级截屏修饰键拖选与倒计时截图。
- **标注与内联富文本**：可自定义工具栏与溢出菜单；支持矩形/椭圆/圆角矩形、箭头、折线、画笔、荧光笔、序号、局部放大、马赛克、模糊、实心遮挡，以及画布内直接编辑富文本与选择系统字体；属性栏支持取色器与滚轮/触控板调粗细及不透明度，支持自由套索多选与二次编辑。
- **纵向滚动长截图**：支持自动与手动滚动模式、步长自适应、实时尾部预览、暂停/撤销与手动滚动无缝接管；未授权开启自动模式时会弹窗引导开启权限。
- **OCR、条码与敏感遮挡**：基于 Apple Vision 进行本地简中/繁中/英文 OCR 与二维码/条形码识别；支持 11 类离线敏感信息自动检测与实心黑色遮挡（输出时可固化并同步更新历史/贴图）。
- **桌面贴图与分组**：支持滚轮缩放与 `⌥` + 滚轮调透明度、裁剪、旋转、镜像、滤镜、颜色卡片、多选批量操作、贴图分组排序、穿透恢复及可选会话恢复。
- **本地历史与全文搜索**：本地 SQLite + FTS5 索引截图内文字，默认保留最近 100 张成图，支持关键词秒搜、继续编辑与导出 PNG/JPEG/WebP。
- **多语言与自动化**：内置简体中文、繁体中文与英文界面；支持自定义全局组合动作、按应用/路径排除热键、屏幕触发角、CLI 与 macOS 快捷指令。

## 安装与权限

1. 打开 DMG，将 `QuanPaste.app` 拖入「应用程序」后启动（升级前建议先退出旧版本）。
2. 从菜单栏 **Q** 图标进入「设置」，可在「隐私与权限」中查看授权状态：
   - **屏幕与系统音频录制**：用于截图、屏幕取色、滚动截图与框选 OCR（QuanPaste 仅截取画面，不录制音频）。
   - **辅助功能**（macOS 27+ 中显示为**设备控制和数据访问**）：用于自动识别窗口控件、超级截屏手势以及自动滚动截图；未授权时仍可手动框选、手动滚动与拼接。
3. **隐私提示**：所有历史图片、OCR 文本与贴图恢复数据均保存在本地 `~/Library/Application Support/QuanPaste/`（未加密）；分享敏感内容前请确认已使用**实心黑色遮挡**。

## 常用快捷键

| 默认全局快捷键 | 动作 |
|---|---|
| `⌥A` | 截图（拖动框选，单击选中候选，`Tab` 或滚轮切换候选） |
| `⌥S` | 贴出剪贴板中的图片、图片文件、文字或 `#RRGGBB` 颜色卡片 |
| `⌥H` | 隐藏或显示所有贴图 |
| `⌥C` | 屏幕取色（单击、`C` 或回车确认，方向键逐像素微调） |
| `⌥R` | 打开历史记录（`⌘F` 聚焦搜索） |

<details>
<summary>截图编辑器常用按键</summary>

| 按键 | 动作 | 按键 | 动作 |
|---|---|---|---|
| `V` | 选择与移动（`⌥` 拖动套索） | `R` / `O` / `U` | 矩形、椭圆、圆角矩形 |
| `A` / `L` / `D` | 箭头、直线、折线 | `B` / `H` / `E` | 画笔、荧光笔、橡皮擦 |
| `T` / `N` | 文字、序号 | `G` | 局部放大 |
| `M` / `F` | 马赛克、模糊 | `X` / `Y` | 实心遮挡、自动检测遮挡 |
| `I` / `F5` | 尺寸与比例、刷新屏幕 | `K` / `J` | 识别文字与条码、滚动截图 |
| `⌘Z` / `⇧⌘Z` | 撤销、重做 | `P` | 贴到桌面 |
| `Enter` / `⌘C` | 复制截图 | `⌘S` / `⇧⌘S` | 另存为、快速保存 |
| `⌥⌘C` / `⌘E` | 复制图片与文件、外部应用打开 | `Esc` | 取消当前操作或退出 |

</details>

## 命令行与快捷指令

安装后可通过 `/Applications/QuanPaste.app/Contents/MacOS/QuanPaste` 调用单实例命令行（退出码：`0` 成功、`1` 失败、`2` 参数错误、`3` 已取消、`4` 缺少录屏权限、`5` 已有交互任务）：

```bash
bin="/Applications/QuanPaste.app/Contents/MacOS/QuanPaste"
"$bin" --help
"$bin" capture [--scroll] [--output screenshot.png]
"$bin" pin [--file screenshot.png]
"$bin" color --format hex
"$bin" ocr [--file screenshot.png]
"$bin" history --search "关键词"
"$bin" --settings
```

macOS「快捷指令」内置四个动作：

| 动作 | 输入 | 返回值 |
|---|---|---|
| 使用 QuanPaste 截图 | 交互框选并确认 | PNG 文件 |
| 使用 QuanPaste 贴图 | 图片文件 | 原图片并显示桌面贴图 |
| 使用 QuanPaste 取色 | 屏幕上选点 | HEX 文本 |
| 使用 QuanPaste 识别文字 | 图片文件（留空则交互框选） | 纯文本 |

## 本地构建

环境要求：Apple Silicon（`arm64`）Mac、Xcode。

```bash
make bootstrap
make test
make build-local
```

常用开发命令：

- `make build-dev`（或 `make build`）：使用本地 `Apple Development` 证书签名，便于在多次重编测试之间保留系统权限；若无本地开发证书，可改用 `make build-local` 生成 ad-hoc 签名包。
- `make lint`：运行 `swift format lint --strict` 与 `shellcheck`（需先 `brew install shellcheck`）。
- Fork 或使用个人签名证书时，可通过环境变量覆盖 Bundle ID（默认 `com.bobmaster.quanpaste`）：

```bash
QUANPASTE_BUNDLE_ID=com.example.quanpaste make build-local
```

## 许可与致谢

- QuanPaste 基于 [MIT License](LICENSE) 开源，源代码与发布说明见 [GitHub 仓库](https://github.com/hibobmaster/QuanPaste)，欢迎在 [Issue 反馈](https://github.com/hibobmaster/QuanPaste/issues) 提交问题或建议。
- WebP 图片编解码使用静态链接的 [libwebp](https://chromium.googlesource.com/webm/libwebp)（BSD-3-Clause），完整第三方许可声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
