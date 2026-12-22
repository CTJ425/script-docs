# 網站原始碼 (site/)

> 最後更新：2026-12-22

[ivan note](../README.md) 的網站：用 Astro 與 [Starlight](https://starlight.astro.build) 把這個 repo 裡的 markdown 產生成工程 Wiki。設計決策記在 [`DESIGN.md`](./DESIGN.md)，產品定位記在 [`../PRODUCT.md`](../PRODUCT.md)，內容規格記在 [`../SPEC.md`](../SPEC.md)。

## 內容從哪來

網站不儲存任何內容，每一頁都直接讀 repo 裡的檔案：

| 種類 | 來源 | 網址 |
| --- | --- | --- |
| SOP | `../sops/<領域>/<slug>.md` | `/sops/<領域>/<slug>/` |
| 原廠手冊 | `../manuals/<產品>/<slug>.md` | `/manuals/<產品>/<slug>/` |
| 腳本 | `../<分類>/<專案>/README.md` | `/scripts/<專案>/` |
| 筆記 | `../notes/<slug>.md`、`../notes/tools/<slug>.md` | `/notes/<slug>/`、`/notes/tools/<slug>/` |
| 首頁 | `../pages/home.md` | `/` |

- **側邊欄**依資料夾自動產生，新增頁面不用改任何設定。資料夾的顯示名稱在 `src/lib/sections.mjs`，沒列出的直接顯示資料夾名。
- **圖片**放在被引用的檔案旁邊，網站把它們放在 `/media/<repo 路徑>`，PNG 與 JPEG 會另外產生 WebP。單獨成段的圖片會自動編號、加上圖說（取自 alt），點了可以放大。
- **站名與標語**讀自根 `README.md` 的第一個 `#` 與第一段。

## 指令

```bash
npm ci

npm run dev         # 開發伺服器，存檔後自動更新（搜尋要 build 之後才有）
npm run build       # 產生 dist/，包含搜尋索引
npm run preview     # 預覽 dist/

npm run check       # astro check：型別檢查
npm run test        # verify-content：build 前的內容規則
npm run test:dist   # verify-dist：檢查 build 出來的網站（需先 build）
npm run verify      # 以上全部，依序；CI 跑的同一道關卡
```

## 部署

網站是純靜態的（`dist/`）。部署在哪裡由環境變數決定，不用改程式：

| 變數 | 意思 | 預設 |
| --- | --- | --- |
| `SITE_URL` | 對外網址的 origin，例如 `https://note.example.com` | Cloudflare Pages 上是 `CF_PAGES_URL`；其他地方是 `http://localhost:4321` |
| `BASE_PATH` | 路徑前綴；網域根目錄就是 `/` | `/` |

**Cloudflare Pages**：由它自己從 repo 建置，push 到 `main` 就重新部署，push 其他分支會產生預覽網址。設定如下：

- Root directory：`site`
- Build command：`npm ci && npm run build`
- Build output directory：`dist`
- 環境變數：`NODE_VERSION=22`，並把 `SITE_URL` 設成正式網域

`public/_headers` 讓 `/_astro/*`（檔名帶雜湊）可以永久快取，`public/_redirects` 把舊網址轉到新位置。

## 架構

| 檔案 | 職責 |
| --- | --- |
| `astro.config.mjs` | Starlight 設定、側邊欄、圖片的 `/media/` 路徑 |
| `scripts/content-sources.mjs` | 純 Node：找出所有內容檔、決定網址、讀站名與部署位置 |
| `src/content.config.ts` | 把內容載入 Starlight，並檢查 frontmatter |
| `src/lib/sections.mjs` | 四個區塊與其下資料夾的顯示名稱 |
| `src/lib/remark-repo.mjs` | 把 GitHub 的 alert 與相對連結轉成網站的形式 |
| `src/lib/rehype-wiki.mjs` | 圖片編號與圖說、圖文並排的步驟、對齊的條列 |
| `src/lib/images.mjs` | 讀圖片尺寸、產生 WebP |
| `src/components/PageTitle.astro` | 封面標題，以及下方的狀態、適用版本與更新日期 |
| `src/components/MarkdownContent.astro` | 段落索引標籤、本頁內容、原廠文件、圖片放大 |
| `src/components/StepProgress.astro` | 標記做到哪一步，下次打開時提示從哪裡繼續 |
| `src/components/ThemeSelect.astro` | 主題按鈕，依淺色、深色、自動輪流切換 |
| `src/content/i18n/zh-TW.json` | 搜尋視窗的中文字樣 |
| `src/components/TwoColumnContent.astro` | 拿掉 Starlight 固定在右側的欄位 |
| `src/components/HomeIndex.astro`、`EntryList.astro` | 首頁的 SOP 與最近更新、頁面清單 |
| `src/pages/[section].astro` | `/sops/`、`/scripts/` 等列表頁 |
| `src/styles/theme.css` | 網站外觀，規則見 `DESIGN.md` |
| `scripts/verify-content.mjs` | build 前：README 日期、SOP 與手冊的標題順序、指令格式 |
| `scripts/verify-dist.mjs` | build 後：網址、轉址、連結與錨點、指令內容、sitemap、搜尋索引 |

## 幾個實作上的決定

- **內容不複製進 `site/`**：自訂 loader 直接讀 repo。項目的 `filePath` 是虛擬的，只用來決定側邊欄的分組，所以「最後更新」與「編輯此頁」由 loader 自己提供。
- **相對連結是為 GitHub 寫的**：指向已發佈的檔案或腳本資料夾時轉成站內網址，指向其他檔案時轉成 GitHub 連結，指向不存在的檔案時 build 失敗。
- **指令和檔案裡寫的完全相同**：關閉 Starlight 對程式碼區塊的檔名推測與註解移除，`verify-dist` 逐區塊比對複製出去的內容。
