# QuanPaste

macOS 14+ · Apple Silicon · MIT · 0.3.0 开发版

常驻菜单栏的截图与贴图工具。Kotlin/Native 静态核心处理选区、颜色、快捷键和保存策略。SwiftUI 提供设置与历史窗口，AppKit 管理交互，ScreenCaptureKit 获取画面。无需安装 Java，无账号和遥测。

## 使用

打开 DMG，将 QuanPaste 拖到「应用程序」后启动。菜单栏折带 Q 图标提供全部入口。首次截图时允许屏幕录制并按系统提示重启。辅助功能权限只用于识别控件，可选。开发签名包仅供本机测试，未经 Apple 公证。

| 快捷键 | 功能 |
|---|---|
| ⌥A | 截图。拖动框选，单击选中候选，Tab 切换候选（含整屏） |
| ⌥S | 把剪贴板图片、文件、文字或 #RRGGBB 贴到桌面 |
| ⌥H | 隐藏或恢复全部贴图 |
| ⌥C | 取色，单击或 C 复制 HEX，Shift+C 复制 RGB，Control+C 复制 HSL |
| ⌥R | 历史记录 |
| Enter / ⌘C · ⌘S · P | 复制 · 选择保存位置 · 贴图 |
| 方向键 / Shift + 方向键 | 移动选区 1 / 10 像素 |
| ⌘Z / ⇧⌘Z · Esc | 撤销 / 重做 · 退出截图 |

### 截图取色和标注

截图时，光标旁显示当前屏幕的像素坐标（左上角为原点）、色块及颜色值。框选后在选区内取色，包含标注效果。单按 Shift 在 HEX 和 RGB 间切换，每次截图默认 HEX。按 C 复制当前格式，Shift+C 直接复制 RGB，Control+C 复制 HSL，均可继续编辑。⌘C 复制整张选区并结束截图。独立取色（⌥C）仍在复制后退出。

悬停工具栏按钮可查看名称和快捷键。框选后可直接按字母切换工具。

| 工具 | 按键 | 工具 | 按键 |
|---|---|---|---|
| 移动 | V | 矩形 | R |
| 椭圆 | O | 箭头 | A |
| 直线 | L | 画笔 | B |
| 文字 | T | 马赛克 | M |
| 模糊 | F | 黑色遮挡 | X |
| 撤销 | ⌘Z | 重做 | ⇧⌘Z |
| 贴图 | P | 保存 | ⌘S |
| 复制截图 | ⌘C / Enter | 取消 | Esc |

移动模式拖动标注，鼠标悬停按退格键删除。敏感文字建议用实心遮挡。

### 贴图

按 P 或点击图钉将选区连同标注原位置顶。拖动图片移动，悬停右上角可复制或关闭。点击贴图获得焦点后，按 ⌘C 复制，Esc 或 ⌘W 关闭当前贴图。关闭贴图不会删除历史记录。

贴图滚轮缩放，Option + 滚轮调透明度，双击还原，右键旋转、翻转、锁定、穿透或关闭。通过菜单栏恢复鼠标交互。

### 自定义快捷键

在「设置 → 快捷键」点击右侧键帽，直接按下新组合即可保存。字母和数字需搭配 ⌘、⌥、⌃ 中至少一个，可叠加 ⇧。F1–F12 可单独使用或搭配修饰键，部分键盘需要按住 Fn。按 Esc 或点击其他位置取消。每行菜单可清除或恢复默认，停用快捷键后仍可从菜单栏运行。注册失败时保留旧配置，菜单中的 ⚠ 表示当前绑定未生效。

### 截图历史

按 ⌥R 打开按日期分组的图库，拖动顶部滑块调整缩略图大小。单击选中，方向键移动，双击或空格切换预览。预览中可缩放和左右切换。Enter 或 ⌘C 复制，P 贴图，成功后收起窗口。⌘S 以默认格式保存，右键可另存为 WebP。Delete 确认删除，Esc 退出预览或关闭窗口。

「设置 → 历史记录」可调整保留数量或清空历史。降低上限需要删除旧图时会先提示删除数量。

保存截图或历史图片时可选择位置并修改文件名。首次打开设置中的目录，以后优先使用上次成功保存的位置。取消或保存失败不会改变记忆，目录失效时回到设置目录。在设置中重新选择保存目录即可重置。

默认以 PNG 保存到 `~/Pictures/QuanPaste`，可选 JPEG 和 WebP（默认无损）。历史默认保留最近 100 张合成图，未加密。关闭记录会保留已有历史，清空会删除历史原图和缩略图。

历史保存在 `~/Library/Application Support/QuanPaste` 下的 history.db、images 和 thumbnails。首次启动将旧 settings.xml 迁移到 UserDefaults，保留 XML。新旧版共用历史，请避免同时启动或使用真实历史做删除测试。

## 本机构建

在 Apple Silicon Mac 上安装完整 Xcode、JDK 25。实测使用 Xcode 27.2 和 Kotlin 2.5.0。首次构建需联网下载编译工具和经 SHA256 校验的 libwebp 1.6.0。

```bash
export JAVA_HOME="$(/usr/libexec/java_home -v 25)"
bash packaging/macos/build.sh
open "$(cat build/last-dev)/QuanPaste.app"
shasum -a 256 -c build/QuanPaste-0.3.0-development.dmg.sha256
```

默认构建 `development`，日常测试请启动 `build/last-dev` 指向的应用。脚本优先沿用上次开发版的 Apple Development 身份，检查新旧应用的签名要求，成功后才更新指针。首次构建有多个开发身份时用 `SIGN_IDENTITY` 指定。签名失败时不会退回临时签名。

CI 或无证书时显式执行 `bash packaging/macos/build.sh local`。此版本使用临时签名，重新构建后可能需要重新授权。请勿用它或 Swift 裸可执行文件代替开发签名版测试系统权限。`release` 仅用于正式发布，需 Developer ID Application 签名身份和已配置的 NOTARY_PROFILE。请勿提交凭据。

构建依次运行共享核心测试、静态库准备、Swift 测试、Release 编译、图标编译、打包及体积检查。可在退出应用后对可执行文件运行以下检查。

```bash
bin="$(cat build/last-dev)/QuanPaste.app/Contents/MacOS/QuanPaste"
"$bin" --test
"$bin" --verify-ui
```

`--test` 使用测试图片与临时数据。`--verify-ui` 在有权限时实际捕获屏幕以测量耗时，画面仅在内存中处理，随后打开和关闭设置与历史。追加 `--measure` 可在每个阶段结束 5 秒后输出 RSS 和 physical footprint。再加 `--idle-minute`，可测量历史窗口关闭 60 秒后的占用。直接启动应用默认只显示菜单栏图标，传入 `--settings` 可直接进入设置。详见 [测试与体积报告](SIZE_REPORT.md)。
