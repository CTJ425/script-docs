# 終端機英文訊息、桌面環境維持中文

> 最後更新：2026-12-22

讓終端機（CLI）指令的輸出訊息變成英文，方便查資料、貼錯誤訊息，同時桌面環境（GNOME 選單、Nautilus 檔案總管）維持繁體中文不受影響。

支援 Fedora／RHEL 系（`dnf`）與 Debian 13（`apt-get`），腳本會依系統上的套件管理器自動選擇。

---

## 一鍵執行

以一般使用者身分執行（腳本內部會用 `sudo` 安裝套件）：

```bash
curl -fsSL https://raw.githubusercontent.com/CTJ425/script-docs/main/script/setup-en-cli-zh-tw-desktop/setup-en-cli-zh-tw-desktop.sh | bash
```

想先看腳本會做什麼，在指令結尾改用 `| bash -s -- --help`，只顯示說明、不做變更。

執行完成後，**完整登出目前的 GNOME 工作階段再重新登入**，桌面環境才會套用新的英文資料夾路徑。

---

## 做了什麼

| 步驟 | 動作 |
| :--- | :--- |
| 1. 安裝語系 | 補齊英文語系，讓 CLI 訊息能顯示英文。Fedora／RHEL 系：`dnf install -y glibc-langpack-en`。Debian：`apt-get install -y locales`，在 `/etc/locale.gen` 啟用 `en_US.UTF-8 UTF-8` 後執行 `locale-gen`；已產生過就略過。 |
| 2. 改資料夾名稱 | 把家目錄下的中文資料夾（下載、文件、桌面、圖片、影片、音樂、公共、範本，以及簡體中文語系留下的「模板」）改成英文名稱（Downloads、Documents、Desktop…），並執行 `xdg-user-dirs-update --force` 更新設定。若英文資料夾已存在，會把中文資料夾內容合併進去再刪除中文資料夾。 |
| 3. 設定 CLI 專用語言 | 在 `~/.bashrc` 加入一段設定：只有在**互動式的終端機視窗（pts）**中才把 `LC_MESSAGES` 與 `LANGUAGE` 設為英文，不會影響桌面環境本身（登入畫面、GNOME 選單仍是中文）。已經加過就會偵測到並略過，不會重複寫入。 |

---

## 注意事項

* 步驟 2 會**搬移／合併**家目錄下的既有資料夾，執行前建議確認資料夾內沒有正在使用中的檔案（例如開啟中的下載工具）。
* Debian 若安裝時設定了 root 密碼，一般使用者預設不在 `sudo` 群組，腳本會在步驟 1 失敗。先以 root 執行 `usermod -aG sudo <使用者>`，重新登入後再執行。
* 找不到某個中文資料夾（例如已經改過名稱）時，該項目會被略過，不會中斷腳本。
* `~/.bashrc` 的設定區塊以 `# >>> CLI 英文訊息設定 (only pts) >>>` 標記，重複執行腳本不會造成重複加入。

---

## 授權

MIT License。
