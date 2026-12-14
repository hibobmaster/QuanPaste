# 0.2.0 · macOS 开发签名版 · 2026-12-14

- 使用 Kotlin/Native 静态核心和 SwiftUI/AppKit，移除 Compose Desktop、内嵌 JVM 与定时轮询。
- 改用原生设置、按需加载的历史网格、系统 SQLite3 和静态 libwebp。沿用原历史库并迁移 XML 偏好。
- 保留折带 Q 菜单栏图标、系统权限入口、标注和贴图。保存失败时可重试。
- 新增签名后 APP 和 DMG 各 30,000,000 字节的构建上限。此版未公证。

# 0.1.0 · macOS 预览版

- 添加菜单栏截图、标注、贴图和像素取色。
- 支持 PNG、JPEG、WebP 有损和无损导出。
- 添加本地历史、快捷键设置和 Apple Silicon 构建脚本。
