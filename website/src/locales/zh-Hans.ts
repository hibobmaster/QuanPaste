import { repo } from "../release.ts";
import { p, ul, type LocaleMeta, type SiteCopy, type LegalCopy } from "./schema.ts";

const appleEula =
  "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
const applePrivacy = "https://www.apple.com/legal/privacy/";

export const meta: LocaleMeta = {
  code: "zh-Hans",
  shortLabel: "简中",
  nativeName: "简体中文",
};

export const siteCopy: SiteCopy = {
  nav: ["工作台", "实测标本", "实机画面", "键位与 CLI", "安装"],
  menu: {
    capture: "框选",
    color: "取色",
    pins: "贴图",
    pinsHidden: "已隐藏",
    download: "下载 DMG",
  },
  intro: "macOS 菜单栏原生截图、标注、长图、贴图与离线遮挡工具",
  desc: "它常驻在 macOS 菜单栏里，随手就能截图、标注、贴在桌面，也能涂黑敏感信息或按文字搜历史记录。所有处理都在你的 Mac 本机完成，无需账号，不连云端，也没有遥测。",
  colophon: "MACOS 14+ · APPLE SILICON · MIT 开源 · 完全本地化",
  title: ["从屏幕裁下一块，", "直接钉在手边。"],
  download: "下载 Mac 版",
  try: "在画布上试一下",
  checksum: "校验 SHA-256",
  free: "MIT 开源免费",
  offline: "0 字节联网",
  demo: "交互式截图标注工作台",
  stageLabel: "FIG. 00 / 实景画布 · 支持拖拽选区、标注、自动遮挡与贴图",
  snaps: ["整块画布", "圆角窗口", "凭据卡片", "发布清单"],
  snapLabel: "窗口识别（Tab 切换）",
  tools: [
    "选区裁剪 (V)",
    "矩形框选 (R)",
    "箭头标注 (A)",
    "序号标记 (N)",
    "实心遮挡 (X)",
    "自动检测敏感信息 (Y)",
    "撤销 (⌘Z)",
    "贴到桌面 (P)",
    "保存 PNG (⌘S)",
    "重置画布",
  ],
  hints: [
    "拖动选区边缘裁剪，或点击上方「窗口识别」标签（Tab 切换）模拟原生窗口吸附。",
    "在选区内拖动，画出带圆角的标记框。",
    "在选区内从起点拖向目标位置，画出指示箭头。",
    "在选区内点击任意位置，依次落点 ① ② ③ 序号标。",
    "在选区内拖动，直接用纯黑像素盖掉敏感文字。",
    "已标出 4 处敏感信息：按 Tab 逐项查看，按 Enter 或点击高亮框涂黑当前项，再点一次 Y 全部涂黑。",
  ],
  redactAll: "全部涂黑",
  redactedDone: "已将敏感项固化为实心黑色像素，可直接贴图或导出 PNG。",
  canvas: {
    winTitle: "QuanPaste — v1.0.0 发布核对单.md",
    cardA: "发布凭据与联系信息",
    ownerLabel: "负责人",
    emailLabel: "邮箱",
    phoneLabel: "电话",
    tokenLabel: "令牌",
    hostLabel: "主机",
    cardB: "发版前核对",
    check1: "验证 arm64 公证 DMG 与 SHA-256",
    check2: "Apple Vision 本地 OCR（简 / 繁 / 英）",
    check3: "发到群里前先涂黑左侧敏感字段",
    swatchTitle: "界面色板",
    status: "原生透明圆角 16pt  ·  本地文字检索  ·  0 字节上传",
  },
  specimensHead: "日常用得最多的四项功能",
  specimensSub:
    "下面四个交互演示还原了 QuanPaste 在 Mac 上的真实操作方式，可以直接滚动、拖动滑块、贴图或输入关键词体验。",
  scrollLab: {
    index: "PLATE 01 / J",
    tag: "纵向滚动长截图",
    title: "自动往下滚，想接手时直接转滚轮。",
    body: "按步长自适应推进，右侧实时拼出尾部预览。遇到复杂页面或想微调停点，直接滑动触控板或鼠标滚轮就能无缝接管；拼歪了随时撤销上一段。",
    autoBtn: "开始自动滚动",
    pauseBtn: "暂停",
    undoBtn: "撤销一段",
    resetBtn: "重置",
    modeIdle: "待机 · 可自动或手动滚",
    modeAuto: "自动步进中",
    modeManual: "手动接管中",
    modeDone: "已到底部",
    tailTitle: "实时尾部拼接",
    realBtn: "查看 Mac 实机录屏",
    docHeader: "CHANGELOG.md — 本地记录",
    entries: [
      {
        ver: "v1.0.0",
        tag: "CAPTURE",
        text: "窗口与子控件识别保留原生透明圆角，支持按住 F5 连续刷新画面。",
      },
      {
        ver: "v0.9.8",
        tag: "SCROLL",
        text: "纵向拼接自适应步长，触控板介入立即切换手动模式，保留尾部对照条。",
      },
      {
        ver: "v0.9.5",
        tag: "VISION",
        text: "Apple Vision 本地识别简中、繁中、英文及条码，自动标记 11 类敏感信息。",
      },
      {
        ver: "v0.9.2",
        tag: "PINS",
        text: "悬浮贴图支持滚轮缩放、⌥+滚轮调不透明度、缩略裁剪、分组与重启恢复。",
      },
      {
        ver: "v0.8.9",
        tag: "SEARCH",
        text: "自动为最近 100 张截图建立本地文字索引，输入关键词即可找到原图并继续编辑。",
      },
      {
        ver: "v0.8.4",
        tag: "CLI",
        text: "单实例命令行与四个 macOS 快捷指令动作，接入脚本与自动化流程。",
      },
    ],
  },
  redactLab: {
    index: "PLATE 02 / Y · K",
    tag: "离线遮挡与本地 OCR",
    title: "打码能被还原，纯黑块不会。",
    body: "用 Apple Vision 在本机读出画面里的中英文与二维码。内置 11 类敏感信息规则（邮箱、手机号、证件号、银行卡、IP、密钥等），确认后以纯黑实心块固化像素，并同步更新关联历史与贴图。",
    sliderLabel: "拖动对比遮挡前后",
    before: "原图",
    after: "纯黑固化",
    cats: ["邮箱", "电话", "令牌", "内网 IP"],
    realBtn: "查看敏感遮挡实机录屏",
  },
  pinLab: {
    index: "PLATE 03 / ⌥S · ⌥C",
    tag: "桌面贴图与色卡",
    title: "对照参数，不必来回切窗口。",
    body: "剪贴板里的图片、文本或 #RRGGBB 色值按 ⌥S 就能悬在所有窗口之上。鼠标滚轮缩放，按住 ⌥ 滚轮调透明度，双击还原 100%，还能分组与穿透点击。",
    pinCodeBtn: "贴出这段代码",
    pinSwatchHint: "点色卡可直接贴到页面上（滚轮缩放，⌥+滚轮调透明）",
    realBtn: "查看 Mac 贴图实机截图",
  },
  historyLab: {
    index: "PLATE 04 / ⌥R",
    tag: "本地历史与全文检索",
    title: "只记得图里两个字，也能翻出来。",
    body: "默认在本机保留最近 100 张截图和识别出的文字。按 ⌥R 打开历史，⌘F 输入关键词就能找到原图，接着继续标注，或导出 PNG / JPEG / WebP。",
    placeholder: "搜搜看：arm64、ops、FrameStyle、#2354F5…",
    none: "本地历史里没有包含该关键词的截图",
    reopen: "载入顶部工作台继续标注",
    storage:
      "~/Library/Application Support/QuanPaste/ · 本地未加密存储 · 默认保留 100 条",
    items: [
      {
        id: "release",
        title: "v1.0.0 发布核对单.png",
        meta: "1200 × 760 · PNG · 2m ago",
        ocr: "QuanPaste Release Checklist ops@studio-north.example arm64 notarized DMG Apple Vision OCR SQLite FTS5",
        preview: "发布凭据 · ops@studio-north.example · arm64 DMG",
        action: "editor",
      },
      {
        id: "frame",
        title: "FrameStyle 贴图配置.png",
        meta: "680 × 410 · WebP · 1h ago",
        ocr: "let config = FrameStyle(radius: 16, border: 0, shadow: true) Scroll to resize opacity #3B82F6",
        preview: "let config = FrameStyle(radius: 16, shadow: true)",
        action: "pin",
      },
      {
        id: "palette",
        title: "界面色卡校验.png",
        meta: "540 × 320 · PNG · Yesterday",
        ocr: "#2354F5 #E84825 #0F766E rgb(35, 84, 245) hsl(226, 91%, 55%) Color Card Swatch",
        preview: "#2354F5 · #E84825 · #0F766E · RGB / HSL",
        action: "color",
      },
      {
        id: "cli",
        title: "终端自动化脚本.png",
        meta: "1024 × 512 · JPEG · 3d ago",
        ocr: "QuanPaste capture --scroll --output page.png ocr --file receipt.png history --search invoice exit code 0",
        preview: "QuanPaste capture --scroll · ocr · history --search",
        action: "cli",
      },
    ],
  },
  gallery: {
    index: "CONTACT SHEET / REAL MACOS APP",
    title: "实机底片",
    sub: "点击任意一格放大查看 QuanPaste 在 macOS 上的真实录屏与截图。",
    frames: [
      {
        file: "capture-annotate.png",
        code: "01 / MARKUP",
        title: "圆角窗口与内联富文本",
        desc: "识别窗口圆角，叠加序号、箭头与系统字体文本框。",
      },
      {
        file: "scroll-capture.gif",
        code: "02 / SCROLL",
        title: "纵向滚动拼接（动图）",
        desc: "自适应步长自动滚屏，右侧同步展示拼接尾部。",
      },
      {
        file: "pin-desktop.png",
        code: "03 / PINS",
        title: "桌面贴图与颜色卡片",
        desc: "代码与 #3B82F6 色卡悬浮于工作区之上，支持滚轮缩放。",
      },
      {
        file: "sensitive-redaction.gif",
        code: "04 / REDACT",
        title: "离线敏感遮挡（动图）",
        desc: "本机检测敏感文本，按 Tab 逐项复核并以纯黑遮挡。",
      },
    ],
  },
  ref: {
    index: "REFERENCE / KEYS & AUTOMATION",
    title: "快捷键、命令行与快捷指令",
    tabGlobal: "全局快捷键",
    tabEditor: "编辑器按键",
    globalKeys: [
      { key: "⌥ A", label: "开始截图（单击选中候选，Tab / 滚轮切换）" },
      { key: "⌥ S", label: "将剪贴板图片、文字或 #RRGGBB 贴到桌面" },
      { key: "⌥ H", label: "一键隐藏或恢复所有桌面贴图" },
      { key: "⌥ C", label: "屏幕取色（方向键 1px 微调，C 复制）" },
      { key: "⌥ R", label: "打开本地历史记录（⌘F 聚焦搜索）" },
    ],
    editorKeys: [
      { key: "V / ⌥拖", label: "移动与选区 / 自由套索多选" },
      { key: "R · O · U", label: "矩形、椭圆、圆角矩形" },
      { key: "A · L · D", label: "箭头、直线、折线" },
      { key: "T · N · G", label: "内联富文本、序号标、局部放大镜" },
      { key: "X · Y · K", label: "纯黑遮挡、自动检测遮挡、OCR 识别" },
      { key: "J · P · F5", label: "纵向滚动截图、贴到桌面、刷新画面" },
    ],
    cliTitle: "单实例命令行",
    cliCopy: "复制命令",
    cliCopied: "已复制",
    cliExit:
      "退出码：0 成功 · 1 失败 · 2 参数错 · 3 取消 · 4 缺录屏权限 · 5 已有截图任务",
    shortcutsTitle: "内置 macOS 快捷指令",
    shortcuts: [
      { name: "使用 QuanPaste 截图", io: "交互框选 → PNG 文件" },
      { name: "使用 QuanPaste 贴图", io: "图片文件 → 桌面悬浮" },
      { name: "使用 QuanPaste 取色", io: "屏幕选点 → HEX 文本" },
      { name: "使用 QuanPaste 识别文字", io: "图片或选区 → 纯文本" },
    ],
  },
  install: {
    index: "INSTALL & PERMISSIONS",
    title: "安装与权限说明",
    steps: [
      {
        n: "01",
        head: "下载并拖入「应用程序」",
        body: "打开 DMG 将 QuanPaste.app 拖进 /Applications 启动（升级前先退出旧版）。如需核对完整性，可下载配套 .sha256 执行 shasum -a 256 -c。",
      },
      {
        n: "02",
        head: "屏幕录制：只读像素，不录音",
        body: "点击菜单栏中的 QuanPaste 图标，进入「设置 → 隐私与权限」。macOS 将该权限标为「屏幕与系统音频录制」，但 QuanPaste 仅用于截图、取色、滚屏与 OCR，绝不录制音频。",
      },
      {
        n: "03",
        head: "辅助功能：可选，按需开启",
        body: "仅用于窗口控件自动识别、超级截屏与自动滚动（macOS 27+ 显示为「设备控制和数据访问」）。不开启时，手动框选与手动滚动拼接照常可用。",
      },
    ],
    privacyBox:
      "本地存储提醒：历史记录、OCR 文本与贴图恢复文件保存在 ~/Library/Application Support/QuanPaste/（未加密）。向外分享含敏感信息的截图前，请用实心黑块遮挡并检查导出结果。",
    latest: "GitHub 全部版本",
    changes: "更新日志",
    issues: "问题反馈",
  },
  eyedropper: {
    title: "取色卡 (⌥C)",
    copy: "复制",
    copied: "已复制",
    pin: "贴成色卡",
  },
  pinControls: {
    move: "移动贴图",
    collapse: "收起或展开",
    close: "关闭",
    tip: "滚轮缩放 · ⌥+滚轮透明 · 双击 100%",
  },
  privacy: "隐私政策",
  terms: "使用条款",
  close: "关闭",
  footer: {
    summary: "常驻菜单栏的 macOS 原生截图、标注、长图与贴图工具。",
    colProduct: "软件",
    colProject: "项目",
    colLegal: "法律",
    downloadDmg: "下载 Mac 版",
    releases: "全部版本",
    changelog: "更新日志",
    github: "GitHub 仓库",
    issues: "问题反馈",
    notices: "第三方声明",
    home: "返回首页",
    copyright: "© 2026 bobmaster · 基于",
    licenseWord: "MIT 许可开源",
    note: "完全本地化 · 无需账号 · 无遥测",
  },
};

export const legalCopy: LegalCopy = {
  privacy: {
    meta: "生效及更新日期：2026 年 12 月 17 日 · 适用产品：QuanPaste（macOS）及官方网站 · 开发者：bobmaster",
    lead: "本隐私政策说明 QuanPaste 在 macOS 设备上的数据处理方式、所申请系统权限的具体用途，以及你在本机管理、撤回授权和删除数据的方法。",
    sections: [
      {
        title: "1. 我们不收集你的个人数据",
        blocks: [
          p(
            "QuanPaste 是一款完全离线运行的 macOS 实用工具，不设账号体系，也不连接开发者服务器。应用不会向开发者或任何第三方收集、上传、共享或出售你的截图画面、剪贴板内容、文字与条码识别结果、颜色采样记录、历史索引或使用行为数据。",
          ),
          p(
            `应用内未集成任何第三方统计分析、崩溃收集、广告网络或跨应用跟踪 SDK。如果你在 macOS「系统设置」中主动开启了向 Apple 共享分析与崩溃日志的选项，相关诊断数据仅由 Apple 按其<a href="${applePrivacy}">隐私政策</a>处理，开发者无法将其关联到你的个人身份。`,
          ),
        ],
      },
      {
        title: "2. 本机处理与数据使用范围",
        blocks: [
          p(
            "截图、标注、滚动拼接、桌面贴图、Apple Vision 本地文字与二维码识别，以及敏感信息自动检测与遮挡，全部在你的 Mac 本地内存和磁盘中完成，仅用于响应你主动触发的操作。",
          ),
          p(
            "当你主动使用「贴图」「打开文件」或「快捷指令 / 命令行」功能时，应用仅读取你明确提供的剪贴板内容或所选文件。当你主动复制、保存文件或通过其他应用打开截图时，导出内容将交由你选择的目标位置或第三方应用处理，并受其各自的隐私与同步设置约束。",
          ),
        ],
      },
      {
        title: "3. macOS 系统权限与撤回方式",
        blocks: [
          p("QuanPaste 仅在对应功能需要时请求以下 macOS 系统权限："),
          ul([
            "<strong>屏幕与系统音频录制</strong>：用于区域与窗口截图、屏幕取色、滚动长截图以及框选区域 OCR。尽管系统权限名称包含「音频」，但 QuanPaste 仅读取屏幕像素，绝不录制、监听或存储任何音频。",
            "<strong>辅助功能</strong>（在 macOS 27 及以上版本中显示为<strong>设备控制和数据访问</strong>）：可选权限，仅用于窗口与界面子控件自动识别、超级截屏手势以及自动滚动截图。未授予该权限时，手动框选截图与手动滚动拼接仍可正常使用。",
          ]),
          p(
            "你可以随时打开 macOS「系统设置 → 隐私与安全性」撤回上述任一授权；撤回后，仅依赖该权限的功能会停止工作，应用内已有设置与历史不受影响。",
          ),
        ],
      },
      {
        title: "4. 本地数据保留、安全与删除",
        blocks: [
          p(
            "为方便回溯与继续编辑，QuanPaste 默认在本机目录 <code>~/Library/Application Support/QuanPaste/</code> 中保存最近 100 条成图记录，以及你开启的可编辑原图、本地文字搜索索引和贴图会话恢复快照。上述文件按常规本地文件保存，应用本身不额外提供独立加密，建议结合 macOS 文件保险箱（FileVault）保护整机磁盘安全。",
          ),
          p("你对这些本机数据拥有完全控制权，可随时通过以下方式调整保留策略或彻底删除："),
          ul([
            "点击菜单栏中的 QuanPaste 图标，在<strong>设置 → 历史记录</strong>中修改保留上限（50 / 100 / 200 / 500 条）、删除单条记录或一键清空全部历史；关闭历史记录功能会停止记录新截图，但不会自动删除既有记录，如需清除请手动执行清空。",
            "关闭本地文字搜索会立即清除 OCR 搜索索引；关闭贴图会话恢复会立即清除贴图恢复存档。",
            "如需彻底移除所有应用数据，退出 QuanPaste 后删除应用程序及本地目录 <code>~/Library/Application Support/QuanPaste/</code> 即可。你另行导出到桌面、文稿或其他目录的文件需自行删除。开发者不持有任何副本，因此也无法远程查看或代为删除你的本地文件。",
          ]),
        ],
      },
      {
        title: "5. 儿童隐私",
        blocks: [
          p(
            "QuanPaste 不收集任何用户的个人身份信息，也不针对儿童收集数据。由于应用全程离线运行且无账号体系，不会获取包括未满 13 周岁（或当地适用法律规定的相应年龄）未成年人在内的任何个人信息。",
          ),
        ],
      },
      {
        title: "6. 官方网站与第三方链接",
        blocks: [
          p(
            "本网站不植入第三方统计脚本、广告 Cookie 或跨站跟踪代码，仅使用浏览器本地存储（<code>localStorage</code>）记住你选择的界面语言，清除浏览器站点数据即可移除。页面上的交互式画布、滚动与检索演示均使用虚构示例素材，仅在当前浏览器内存中运行，刷新后重置，不会访问你的屏幕或本地文件。",
          ),
          p(
            "托管本网站的静态服务商可能出于网络传输与安全防护目的处理标准 HTTP 访问日志（如 IP 地址与请求时间）。当你点击页面链接前往 GitHub 下载安装包或提交反馈时，相关访问适用 GitHub 的隐私声明。",
          ),
        ],
      },
      {
        title: "7. 政策更新与联系方式",
        blocks: [
          p(
            "如果 QuanPaste 的数据处理方式或适用法规发生变化，我们会在本页面更新隐私政策并同步修改顶部的生效日期。对于涉及权限范围或数据处理原则的实质性调整，我们也会在版本更新日志中明确说明。",
          ),
          p(
            `如对本隐私政策有疑问或需要支持，请通过项目的公开问题区联系开发者 bobmaster（请勿在公开帖子中附带个人身份信息或未遮挡的敏感截图）：<a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
  terms: {
    meta: "生效及更新日期：2026 年 12 月 17 日 · 适用产品：QuanPaste（macOS）及官方网站 · 开发者：bobmaster",
    lead: "以下条款适用于你对 QuanPaste macOS 应用程序、配套命令行工具、Apple 快捷指令动作以及本网站的使用。下载、安装或使用 QuanPaste 即表示你理解并同意下列内容。",
    sections: [
      {
        title: "1. 适用范围与 App Store 协议关系",
        blocks: [
          p(
            `如果你通过 Mac App Store 获取 QuanPaste，你对该应用的使用同时受 Apple 标准<a href="${appleEula}">许可应用程序最终用户许可协议（Standard EULA）</a>约束。本使用条款作为网站与开源分发补充说明，不修改或替代 Apple 的标准 EULA；Apple 并非本网站条款的当事方，亦不对本网站或通过 GitHub 自行构建的版本承担维护或支持义务。`,
          ),
        ],
      },
      {
        title: "2. 开源许可与第三方组件",
        blocks: [
          p(
            `QuanPaste 的公开源代码基于 MIT 许可发布。你在复制、修改、合并或分发源代码及二进制构建时，应保留原始版权声明与许可文本。应用集成的第三方开源组件（包括静态链接的 libwebp，采用 BSD-3-Clause 许可）适用其各自声明。完整文本见 <a href="${repo}/blob/main/LICENSE">MIT License</a> 与 <a href="${repo}/blob/main/THIRD_PARTY_NOTICES.md">第三方许可声明</a>。`,
          ),
        ],
      },
      {
        title: "3. 合法使用与输出复核义务",
        blocks: [
          p(
            "你仅可将 QuanPaste 用于你有合法权限截取、编辑、识别和分享的内容，并应自行遵守所适用法律法规以及他人的隐私权、著作权与保密义务。",
          ),
          p(
            "本机 OCR 文字识别、条码解析、纵向滚动拼接以及敏感信息自动检测均属于辅助功能，受字体、排版、分辨率和页面滚动机制影响，可能出现漏检、误检或拼接错位。向外发送或公开任何包含敏感信息的图片前，请务必人工检查最终导出文件，并确认已使用实心黑色遮挡而非模糊或马赛克。",
          ),
        ],
      },
      {
        title: "4. 本地文件备份与网站演示",
        blocks: [
          p(
            "QuanPaste 的历史记录、可编辑原图与贴图恢复数据仅保存在你的 Mac 本机，不提供云端同步或远程找回。请自行对重要图片和工作文件保留独立备份。本网站内的交互式画布与功能标本仅用于展示操作方式，不构成针对特定运行环境的适配承诺。",
          ),
        ],
      },
      {
        title: "5. 免责声明与责任限制",
        blocks: [
          p(
            "在适用法律允许的最大范围内，QuanPaste 软件及本网站按「现状」与「可用」基础提供，不附带任何明示或默示担保（包括但不限于适销性、特定用途适用性或不侵权的默示担保）。因使用或无法使用本软件、本地数据丢失或未充分遮挡敏感内容所产生的间接、附带或后果性损失，开发者不承担赔偿责任。",
          ),
          p(
            "本条款中的任何限制均不影响你依据所在司法辖区消费者保护法享有的不可放弃法定权利。",
          ),
        ],
      },
      {
        title: "6. 条款变更与联系方式",
        blocks: [
          p(
            "我们可能会随应用功能或分发渠道的变化更新本使用条款，并在页面顶部标明最新生效日期。修订后的条款一经发布即生效；继续使用本软件或本网站即表示你接受更新后的内容。",
          ),
          p(
            `如需反馈问题或联系开发者 bobmaster，请前往项目公开问题区（请勿发布个人隐私或敏感截图）：<a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
};
