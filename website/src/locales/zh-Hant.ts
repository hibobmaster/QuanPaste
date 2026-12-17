import { repo } from "../release.ts";
import { p, ul, type LocaleMeta, type SiteCopy, type LegalCopy } from "./schema.ts";

const appleEula =
  "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";
const applePrivacy = "https://www.apple.com/legal/privacy/";

export const meta: LocaleMeta = {
  code: "zh-Hant",
  shortLabel: "繁中",
  nativeName: "繁體中文",
};

export const siteCopy: SiteCopy = {
  nav: ["工作台", "實測標本", "實機畫面", "鍵位與 CLI", "安裝"],
  menu: {
    capture: "框選",
    color: "取色",
    pins: "貼圖",
    pinsHidden: "已隱藏",
    download: "下載 DMG",
  },
  intro: "macOS 選單列原生截圖、標註、長圖、貼圖與離線遮蔽工具",
  desc: "它常駐在 macOS 選單列裡，隨手就能截圖、標註、貼在桌面，也能塗黑敏感資訊或按文字搜尋歷史記錄。所有處理都在你的 Mac 本機完成，無需帳號，不連雲端，也沒有遙測。",
  colophon: "MACOS 14+ · APPLE SILICON · MIT 開源 · 完全本機化",
  title: ["從螢幕裁下一塊，", "直接釘在手邊。"],
  download: "下載 Mac 版",
  try: "在畫布上試一下",
  checksum: "校驗 SHA-256",
  free: "MIT 開源免費",
  offline: "0 位元組連網",
  demo: "互動式截圖標註工作台",
  stageLabel: "FIG. 00 / 實景畫布 · 支援拖曳選區、標註、自動遮蔽與貼圖",
  snaps: ["整塊畫布", "圓角視窗", "憑證卡片", "發佈清單"],
  snapLabel: "視窗辨識（Tab 切換）",
  tools: [
    "選區裁切 (V)",
    "矩形框選 (R)",
    "箭頭標註 (A)",
    "序號標記 (N)",
    "實心遮蔽 (X)",
    "自動偵測敏感資訊 (Y)",
    "復原 (⌘Z)",
    "貼到桌面 (P)",
    "儲存 PNG (⌘S)",
    "重設畫布",
  ],
  hints: [
    "拖曳選區邊緣裁切，或點擊上方「視窗辨識」標籤（Tab 切換）模擬原生視窗吸附。",
    "在選區內拖曳，畫出帶圓角的標記框。",
    "在選區內從起點拖向目標位置，畫出指示箭頭。",
    "在選區內點擊任意位置，依序落點 ① ② ③ 序號標。",
    "在選區內拖曳，直接用純黑像素蓋掉敏感文字。",
    "已標出 4 處敏感資訊：按 Tab 逐項檢視，按 Enter 或點擊高亮框塗黑目前項目，再點一次 Y 全部塗黑。",
  ],
  redactAll: "全部塗黑",
  redactedDone: "已將敏感項固化為實心黑色像素，可直接貼圖或匯出 PNG。",
  canvas: {
    winTitle: "QuanPaste — v1.0.0 發佈核對單.md",
    cardA: "發佈憑證與聯絡資訊",
    ownerLabel: "負責人",
    emailLabel: "信箱",
    phoneLabel: "電話",
    tokenLabel: "權杖",
    hostLabel: "主機",
    cardB: "發佈前核對",
    check1: "驗證 arm64 公證 DMG 與 SHA-256",
    check2: "Apple Vision 本機 OCR（簡 / 繁 / 英）",
    check3: "發到群裡前先塗黑左側敏感欄位",
    swatchTitle: "介面色板",
    status: "原生透明圓角 16pt  ·  本機文字檢索  ·  0 位元組上傳",
  },
  specimensHead: "日常用得最多的四項功能",
  specimensSub:
    "下面四個互動示範還原了 QuanPaste 在 Mac 上的真實操作方式，可以直接捲動、拖曳滑桿、貼圖或輸入關鍵字體驗。",
  scrollLab: {
    index: "PLATE 01 / J",
    tag: "縱向捲動長截圖",
    title: "自動往下捲，想接手時直接轉滾輪。",
    body: "按步長自適應推進，右側即時拼出尾部預覽。遇到複雜頁面或想微調停點，直接滑動觸控板或滑鼠滾輪就能無縫接管；拼歪了隨時復原上一段。",
    autoBtn: "開始自動捲動",
    pauseBtn: "暫停",
    undoBtn: "復原一段",
    resetBtn: "重設",
    modeIdle: "待機 · 可自動或手動捲",
    modeAuto: "自動步進中",
    modeManual: "手動接管中",
    modeDone: "已到底部",
    tailTitle: "即時尾部拼接",
    realBtn: "查看 Mac 實機錄影",
    docHeader: "CHANGELOG.md — 本機記錄",
    entries: [
      {
        ver: "v1.0.0",
        tag: "CAPTURE",
        text: "視窗與子控制項辨識保留原生透明圓角，支援按住 F5 連續重新整理畫面。",
      },
      {
        ver: "v0.9.8",
        tag: "SCROLL",
        text: "縱向拼接自適應步長，觸控板介入立即切換手動模式，保留尾部對照條。",
      },
      {
        ver: "v0.9.5",
        tag: "VISION",
        text: "Apple Vision 本機辨識簡中、繁中、英文及條碼，自動標記 11 類敏感資訊。",
      },
      {
        ver: "v0.9.2",
        tag: "PINS",
        text: "懸浮貼圖支援滾輪縮放、⌥+滾輪調不透明度、縮圖裁切、分組與重啟還原。",
      },
      {
        ver: "v0.8.9",
        tag: "SEARCH",
        text: "自動為最近 100 張截圖建立本機文字索引，輸入關鍵字即可找到原圖並繼續編輯。",
      },
      {
        ver: "v0.8.4",
        tag: "CLI",
        text: "單實例命令列與四個 macOS 捷徑動作，接入腳本與自動化流程。",
      },
    ],
  },
  redactLab: {
    index: "PLATE 02 / Y · K",
    tag: "離線遮蔽與本機 OCR",
    title: "打碼可能被還原，純黑塊不會。",
    body: "用 Apple Vision 在本機讀出畫面裡的中英文與二維碼。內建 11 類敏感資訊規則（信箱、手機號、證件號、銀行卡、IP、金鑰等），確認後以純黑實心塊固化像素，並同步更新關聯歷史與貼圖。",
    sliderLabel: "拖曳對比遮蔽前後",
    before: "原圖",
    after: "純黑固化",
    cats: ["信箱", "電話", "權杖", "內網 IP"],
    realBtn: "查看敏感遮蔽實機錄影",
  },
  pinLab: {
    index: "PLATE 03 / ⌥S · ⌥C",
    tag: "桌面貼圖與色卡",
    title: "對照參數，不必來回切視窗。",
    body: "剪貼簿裡的圖片、文字或 #RRGGBB 色值按 ⌥S 就能懸在所有視窗之上。滑鼠滾輪縮放，按住 ⌥ 滾輪調透明度，雙擊還原 100%，還能分組與穿透點擊。",
    pinCodeBtn: "貼出這段程式碼",
    pinSwatchHint: "點色卡可直接貼到頁面上（滾輪縮放，⌥+滾輪調透明）",
    realBtn: "查看 Mac 貼圖實機截圖",
  },
  historyLab: {
    index: "PLATE 04 / ⌥R",
    tag: "本機歷史與全文檢索",
    title: "只記得圖裡兩個字，也能翻出來。",
    body: "預設在本機保留最近 100 張截圖和辨識出的文字。按 ⌥R 開啟歷史，⌘F 輸入關鍵字就能找到原圖，接著繼續標註，或匯出 PNG / JPEG / WebP。",
    placeholder: "搜搜看：arm64、ops、FrameStyle、#2354F5…",
    none: "本機歷史裡沒有包含該關鍵字的截圖",
    reopen: "載入頂部工作台繼續標註",
    storage:
      "~/Library/Application Support/QuanPaste/ · 本機未加密儲存 · 預設保留 100 筆",
    items: [
      {
        id: "release",
        title: "v1.0.0 發佈核對單.png",
        meta: "1200 × 760 · PNG · 2m ago",
        ocr: "QuanPaste Release Checklist ops@studio-north.example arm64 notarized DMG Apple Vision OCR SQLite FTS5",
        preview: "發佈憑證 · ops@studio-north.example · arm64 DMG",
        action: "editor",
      },
      {
        id: "frame",
        title: "FrameStyle 貼圖設定.png",
        meta: "680 × 410 · WebP · 1h ago",
        ocr: "let config = FrameStyle(radius: 16, border: 0, shadow: true) Scroll to resize opacity #3B82F6",
        preview: "let config = FrameStyle(radius: 16, shadow: true)",
        action: "pin",
      },
      {
        id: "palette",
        title: "介面色卡校驗.png",
        meta: "540 × 320 · PNG · Yesterday",
        ocr: "#2354F5 #E84825 #0F766E rgb(35, 84, 245) hsl(226, 91%, 55%) Color Card Swatch",
        preview: "#2354F5 · #E84825 · #0F766E · RGB / HSL",
        action: "color",
      },
      {
        id: "cli",
        title: "終端機自動化腳本.png",
        meta: "1024 × 512 · JPEG · 3d ago",
        ocr: "QuanPaste capture --scroll --output page.png ocr --file receipt.png history --search invoice exit code 0",
        preview: "QuanPaste capture --scroll · ocr · history --search",
        action: "cli",
      },
    ],
  },
  gallery: {
    index: "CONTACT SHEET / REAL MACOS APP",
    title: "實機底片",
    sub: "點擊任意一格放大檢視 QuanPaste 在 macOS 上的真實錄影與截圖。",
    frames: [
      {
        file: "capture-annotate.png",
        code: "01 / MARKUP",
        title: "圓角視窗與內聯富文本",
        desc: "辨識視窗圓角，疊加序號、箭頭與系統字體文字框。",
      },
      {
        file: "scroll-capture.gif",
        code: "02 / SCROLL",
        title: "縱向捲動拼接（動圖）",
        desc: "自適應步長自動捲屏，右側同步展示拼接尾部。",
      },
      {
        file: "pin-desktop.png",
        code: "03 / PINS",
        title: "桌面貼圖與顏色卡片",
        desc: "程式碼與 #3B82F6 色卡懸浮於工作區之上，支援滾輪縮放。",
      },
      {
        file: "sensitive-redaction.gif",
        code: "04 / REDACT",
        title: "離線敏感遮蔽（動圖）",
        desc: "本機偵測敏感文字，按 Tab 逐項檢查並以純黑遮蔽。",
      },
    ],
  },
  ref: {
    index: "REFERENCE / KEYS & AUTOMATION",
    title: "快捷鍵、命令列與捷徑",
    tabGlobal: "全域快捷鍵",
    tabEditor: "編輯器按鍵",
    globalKeys: [
      { key: "⌥ A", label: "開始截圖（單擊選中候選，Tab / 滾輪切換）" },
      { key: "⌥ S", label: "將剪貼簿圖片、文字或 #RRGGBB 貼到桌面" },
      { key: "⌥ H", label: "一鍵隱藏或還原所有桌面貼圖" },
      { key: "⌥ C", label: "螢幕取色（方向鍵 1px 微調，C 複製）" },
      { key: "⌥ R", label: "開啟本機歷史記錄（⌘F 聚焦搜尋）" },
    ],
    editorKeys: [
      { key: "V / ⌥拖曳", label: "移動與選區 / 自由套索多選" },
      { key: "R · O · U", label: "矩形、橢圓、圓角矩形" },
      { key: "A · L · D", label: "箭頭、直線、折線" },
      { key: "T · N · G", label: "內聯富文本、序號標、局部放大鏡" },
      { key: "X · Y · K", label: "純黑遮蔽、自動偵測遮蔽、OCR 辨識" },
      { key: "J · P · F5", label: "縱向捲動截圖、貼到桌面、重新整理畫面" },
    ],
    cliTitle: "單實例命令列",
    cliCopy: "複製命令",
    cliCopied: "已複製",
    cliExit:
      "結束碼：0 成功 · 1 失敗 · 2 參數錯 · 3 取消 · 4 缺錄屏權限 · 5 已有截圖任務",
    shortcutsTitle: "內建 macOS 捷徑",
    shortcuts: [
      { name: "使用 QuanPaste 截圖", io: "互動框選 → PNG 檔案" },
      { name: "使用 QuanPaste 貼圖", io: "圖片檔案 → 桌面懸浮" },
      { name: "使用 QuanPaste 取色", io: "螢幕選點 → HEX 文字" },
      { name: "使用 QuanPaste 辨識文字", io: "圖片或選區 → 純文字" },
    ],
  },
  install: {
    index: "INSTALL & PERMISSIONS",
    title: "安裝與權限說明",
    steps: [
      {
        n: "01",
        head: "下載並拖入「應用程式」",
        body: "開啟 DMG 將 QuanPaste.app 拖進 /Applications 啟動（升級前先結束舊版）。如需核對完整性，可下載配套 .sha256 執行 shasum -a 256 -c。",
      },
      {
        n: "02",
        head: "螢幕錄製：只讀像素，不錄音",
        body: "點擊選單列中的 QuanPaste 圖示，進入「設定 → 隱私權與權限」。macOS 將該權限標為「螢幕與系統音訊錄製」，但 QuanPaste 僅用於截圖、取色、捲動與 OCR，絕不錄製音訊。",
      },
      {
        n: "03",
        head: "輔助使用：可選，按需開啟",
        body: "僅用於視窗控制項自動辨識、超級截屏與自動捲動（macOS 27+ 顯示為「裝置控制與資料存取」）。不開啟時，手動框選與手動捲動拼接照常可用。",
      },
    ],
    privacyBox:
      "本機儲存提醒：歷史記錄、OCR 文字與貼圖還原檔案儲存在 ~/Library/Application Support/QuanPaste/（未加密）。向外分享含敏感資訊的截圖前，請用實心黑塊遮蔽並檢查匯出結果。",
    latest: "GitHub 全部版本",
    changes: "更新日誌",
    issues: "問題回報",
  },
  eyedropper: {
    title: "取色卡 (⌥C)",
    copy: "複製",
    copied: "已複製",
    pin: "貼成色卡",
  },
  pinControls: {
    move: "移動貼圖",
    collapse: "收合或展開",
    close: "關閉",
    tip: "滾輪縮放 · ⌥+滾輪透明 · 雙擊 100%",
  },
  privacy: "隱私權政策",
  terms: "使用條款",
  close: "關閉",
  footer: {
    summary: "常駐選單列的 macOS 原生截圖、標註、長圖與貼圖工具。",
    colProduct: "軟體",
    colProject: "專案",
    colLegal: "法律",
    downloadDmg: "下載 Mac 版",
    releases: "全部版本",
    changelog: "更新日誌",
    github: "GitHub 儲存庫",
    issues: "問題回報",
    notices: "第三方聲明",
    home: "返回首頁",
    copyright: "© 2026 bobmaster · 採用",
    licenseWord: "MIT 授權開源",
    note: "完全本機化 · 無需帳號 · 無遙測",
  },
};

export const legalCopy: LegalCopy = {
  privacy: {
    meta: "生效及更新日期：2026 年 12 月 17 日 · 適用產品：QuanPaste（macOS）及官方網站 · 開發者：bobmaster",
    lead: "本隱私權政策說明 QuanPaste 在 macOS 裝置上的資料處理方式、所申請系統權限的具體用途，以及你在本機管理、撤回授權與刪除資料的方法。",
    sections: [
      {
        title: "1. 我們不收集你的個人資料",
        blocks: [
          p(
            "QuanPaste 是一款完全離線運作的 macOS 實用工具，不設帳號體系，也不連線至開發者伺服器。應用程式不會向開發者或任何第三方收集、上傳、分享或出售你的截圖畫面、剪貼簿內容、文字與條碼辨識結果、取色記錄、歷史索引或使用行為資料。",
          ),
          p(
            `應用程式內未整合任何第三方統計分析、當機收集、廣告聯播網或跨應用程式追蹤 SDK。若你在 macOS「系統設定」中主動開啟向 Apple 分享分析與當機記錄的選項，相關診斷資料僅由 Apple 依其<a href="${applePrivacy}">隱私權政策</a>處理，開發者無法將其關聯至你的個人身分。`,
          ),
        ],
      },
      {
        title: "2. 本機處理與資料使用範圍",
        blocks: [
          p(
            "截圖、標註、捲動拼接、桌面貼圖、Apple Vision 本機文字與二維碼辨識，以及敏感資訊自動偵測與遮蔽，全部在你的 Mac 本機記憶體與磁碟中完成，僅用於回應你主動觸發的操作。",
          ),
          p(
            "當你主動使用「貼圖」、「開啟檔案」或「捷徑／命令列」功能時，應用程式僅讀取你明確提供的剪貼簿內容或所選檔案。當你主動複製、儲存檔案或透過其他應用程式開啟截圖時，匯出內容將交由你選擇的目的地或第三方應用程式處理，並受其各自的隱私與同步設定約束。",
          ),
        ],
      },
      {
        title: "3. macOS 系統權限與撤回方式",
        blocks: [
          p("QuanPaste 僅在對應功能需要時請求以下 macOS 系統權限："),
          ul([
            "<strong>螢幕與系統音訊錄製</strong>：用於區域與視窗截圖、螢幕取色、捲動長截圖及框選區域 OCR。儘管系統權限名稱包含「音訊」，但 QuanPaste 僅讀取螢幕像素，絕不錄製、監聽或儲存任何音訊。",
            "<strong>輔助使用</strong>（在 macOS 27 及以上版本中顯示為<strong>裝置控制與資料存取</strong>）：可選權限，僅用於視窗與介面子控制項自動辨識、超級截屏手勢及自動捲動截圖。未授予此權限時，手動框選截圖與手動捲動拼接仍可正常使用。",
          ]),
          p(
            "你可以隨時開啟 macOS「系統設定 → 隱私權與安全性」撤回上述任一授權；撤回後，僅依賴該權限的功能會停止運作，應用程式內既有設定與歷史不受影響。",
          ),
        ],
      },
      {
        title: "4. 本機資料保留、安全與刪除",
        blocks: [
          p(
            "為方便回溯與繼續編輯，QuanPaste 預設在本機目錄 <code>~/Library/Application Support/QuanPaste/</code> 中保存最近 100 筆成圖記錄，以及你開啟的可編輯原圖、本機文字搜尋索引與貼圖工作階段還原快照。上述檔案以一般本機檔案儲存，應用程式本身不額外提供獨立加密，建議搭配 macOS 檔案保險箱（FileVault）保護整機磁碟安全。",
          ),
          p("你對這些本機資料擁有完全控制權，可隨時透過以下方式調整保留策略或徹底刪除："),
          ul([
            "點擊選單列中的 QuanPaste 圖示，在<strong>設定 → 歷史記錄</strong>中調整保留上限（50 / 100 / 200 / 500 筆）、刪除單筆記錄或一鍵清空全部歷史；關閉歷史記錄功能會停止記錄新截圖，但不會自動刪除既有記錄，如需清除請手動執行清空。",
            "關閉本機文字搜尋會立即清除 OCR 搜尋索引；關閉貼圖工作階段還原會立即清除貼圖還原封存檔。",
            "如需徹底移除所有應用程式資料，結束 QuanPaste 後刪除應用程式及本機目錄 <code>~/Library/Application Support/QuanPaste/</code> 即可。你另行匯出至桌面、文件或其他目錄的檔案需自行刪除。開發者不持有任何副本，因此也無法遠端檢視或代為刪除你的本機檔案。",
          ]),
        ],
      },
      {
        title: "5. 兒童隱私",
        blocks: [
          p(
            "QuanPaste 不收集任何使用者的個人身分資訊，也不針對兒童收集資料。由於應用程式全程離線運作且無帳號體系，不會取得包括未滿 13 歲（或當地適用法律規定年齡）未成年人在內的任何個人資訊。",
          ),
        ],
      },
      {
        title: "6. 官方網站與第三方連結",
        blocks: [
          p(
            "本網站不植入第三方統計指令碼、廣告 Cookie 或跨站追蹤程式碼，僅使用瀏覽器本機儲存（<code>localStorage</code>）記住你選擇的介面語言，清除瀏覽器網站資料即可移除。頁面上的互動式畫布、捲動與檢索示範均使用虛構範例素材，僅在目前瀏覽器記憶體中執行，重新整理後重設，不會存取你的螢幕或本機檔案。",
          ),
          p(
            "託管本網站的靜態服務商可能出於網路傳輸與安全防護目的處理標準 HTTP 存取記錄（如 IP 位址與請求時間）。當你點擊頁面連結前往 GitHub 下載安裝檔或提交回報時，相關存取適用 GitHub 的隱私權聲明。",
          ),
        ],
      },
      {
        title: "7. 政策更新與聯絡方式",
        blocks: [
          p(
            "如果 QuanPaste 的資料處理方式或適用法規有所變更，我們會在本頁面更新隱私權政策並同步修改頂部的生效日期。對於涉及權限範圍或資料處理原則的實質調整，我們也會在版本更新日誌中明確說明。",
          ),
          p(
            `如對本隱私權政策有疑問或需要協助，請透過專案的公開問題區聯絡開發者 bobmaster（請勿在公開貼文中附帶個人身分資訊或未遮蔽的敏感截圖）：<a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
  terms: {
    meta: "生效及更新日期：2026 年 12 月 17 日 · 適用產品：QuanPaste（macOS）及官方網站 · 開發者：bobmaster",
    lead: "以下條款適用於你對 QuanPaste macOS 應用程式、配套命令列工具、Apple 捷徑動作以及本網站的使用。下載、安裝或使用 QuanPaste 即表示你理解並同意下列內容。",
    sections: [
      {
        title: "1. 適用範圍與 App Store 協議關係",
        blocks: [
          p(
            `若你透過 Mac App Store 取得 QuanPaste，你對該應用程式的使用同時受 Apple 標準<a href="${appleEula}">授權應用程式最終使用者授權協議（Standard EULA）</a>約束。本使用條款作為網站與開源散布補充說明，不修改或取代 Apple 的標準 EULA；Apple 並非本網站條款的當事方，亦不對本網站或透過 GitHub 自行建置的版本承擔維護或支援義務。`,
          ),
        ],
      },
      {
        title: "2. 開源授權與第三方元件",
        blocks: [
          p(
            `QuanPaste 的公開原始碼基於 MIT 授權釋出。你在複製、修改、合併或散布原始碼及二進位建置時，應保留原始著作權聲明與授權條文。應用程式整合的第三方開源元件（包括靜態連結的 libwebp，採用 BSD-3-Clause 授權）適用其各自聲明。完整條文見 <a href="${repo}/blob/main/LICENSE">MIT License</a> 與 <a href="${repo}/blob/main/THIRD_PARTY_NOTICES.md">第三方授權聲明</a>。`,
          ),
        ],
      },
      {
        title: "3. 合法使用與輸出複核義務",
        blocks: [
          p(
            "你僅可將 QuanPaste 用於你有合法權限擷取、編輯、辨識與分享的內容，並應自行遵守適用法規以及他人的隱私權、著作權與保密義務。",
          ),
          p(
            "本機 OCR 文字辨識、條碼解析、縱向捲動拼接以及敏感資訊自動偵測均屬於輔助功能，受字體、排版、解析度與頁面捲動機制影響，可能出現漏檢、誤檢或拼接錯位。向外傳送或公開任何包含敏感資訊的圖片前，請務必人工檢查最終匯出檔案，並確認已使用實心黑色遮蔽而非模糊或馬賽克。",
          ),
        ],
      },
      {
        title: "4. 本機檔案備份與網站示範",
        blocks: [
          p(
            "QuanPaste 的歷史記錄、可編輯原圖與貼圖還原資料僅儲存在你的 Mac 本機，不提供雲端同步或遠端找回。請自行對重要圖片與工作檔案保留獨立備份。本網站內的互動式畫布與功能標本僅用於展示操作方式，不構成針對特定運作環境的適配承諾。",
          ),
        ],
      },
      {
        title: "5. 免責聲明與責任限制",
        blocks: [
          p(
            "在適用法律允許的最大範圍內，QuanPaste 軟體及本網站依「現狀」與「可用」基礎提供，不附帶任何明示或默示擔保（包括但不限於適售性、特定用途適用性或不侵權的默示擔保）。因使用或無法使用本軟體、本機資料遺失或未充分遮蔽敏感內容所產生的間接、附帶或衍生性損失，開發者不承擔賠償責任。",
          ),
          p(
            "本條款中的任何限制均不影響你依據所在司法管轄區消費者保護法享有的不可放棄法定權利。",
          ),
        ],
      },
      {
        title: "6. 條款變更與聯絡方式",
        blocks: [
          p(
            "我們可能會隨應用程式功能或散布管道的變化更新本使用條款，並在頁面頂部標明最新生效日期。修訂後的條款一經發布即生效；繼續使用本軟體或本網站即表示你接受更新後的內容。",
          ),
          p(
            `如需回報問題或聯絡開發者 bobmaster，請前往專案公開問題區（請勿發布個人隱私或敏感截圖）：<a href="${repo}/issues">GitHub Issues ↗</a>`,
          ),
        ],
      },
    ],
  },
};
