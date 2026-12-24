---
title: Veeam 9.5 備份與還原 Hyper-V 虛擬機
description: 歷史紀錄：在實驗環境（ESXi 巢狀虛擬化）部署 Windows Server 2012 R2 Hyper-V，並以 Veeam 9.5 執行 Hyper-V 整機備份與還原。
status: deprecated
appliesTo: [Veeam Backup & Replication 9.5, Windows Server 2012 R2 Hyper-V]
updated: 2026-12-24
source:
  - title: Veeam Product Lifecycle
    url: https://www.veeam.com/product-lifecycle.html
  - title: Windows Server 2012 R2 Lifecycle
    url: https://learn.microsoft.com/en-us/lifecycle/products/windows-server-2012-r2
  - title: Veeam 9.5 User Guide for Microsoft Hyper-V（Archived）
    url: https://helpcenter.veeam.com/archive/backup/95/hyperv/overview.html
  - title: Veeam Backup & Replication Current User Guide（現行版本替代文件）
    url: https://helpcenter.veeam.com/docs/vbr/userguide/overview.html
tags: [veeam, hyper-v, backup, restore, windows]
---

> [!WARNING]
> 本頁為約 2017 年實驗環境的歷史紀錄。Veeam Backup & Replication 9.5 與 Windows Server 2012 R2（延伸支援於 2023-10-10 結束）均已停止支援。現行環境請參考 [Veeam Backup & Replication User Guide](https://helpcenter.veeam.com/docs/vbr/userguide/overview.html)。

這份紀錄整理在 Windows Server 2012 R2 Hyper-V 單機主機（`192.0.2.237`）加入 Veeam 9.5 管理、建立 Hyper-V 備份工作與執行整機還原的步驟。原稿在 ESXi 上以巢狀虛擬化（Nested Virtualization）跑 Hyper-V，該部分**僅限實驗測試**。

## 適用範圍

- **適用**：Windows Server 2012 R2 單機 Hyper-V 主機，透過 Veeam Backup & Replication 9.5 進行整台虛擬機備份與還原。
- **不適用**：正式環境使用 ESXi 巢狀虛擬化承載 Hyper-V（效能與穩定度皆不適合上線），或新版 Veeam v12／v13 與 Windows Server 2022／2025 Hyper-V 叢集。
- **變更內容**：（實驗環境可選）於 ESXi `.vmx` 啟用巢狀虛擬化並安裝 Hyper-V 角色與測試 VM；在 Veeam 新增 Hyper-V 獨立主機、建立 Backup Job 並執行整機還原。
- **所需權限**：Hyper-V 主機本機／網域系統管理員權限、Veeam 管理員權限（若做 ESXi 巢狀實驗另需 ESXi root 權限）。
- **服務影響**：備份作業不中斷 Hyper-V 虛擬機運作；**還原時若選擇「Restore to the original location」，會直接覆寫並取代原有虛擬機**。

## 事前準備

1. 已完成 Veeam 9.5 主機（`192.0.2.235`）與備份存放庫（`192.0.2.230`，正確名稱為 Backup Repository）建置，見 [Veeam 9.5 安裝與 Linux 備份存放庫設定](./veeam-95-install.md)。
2. 確認 Hyper-V 主機（`192.0.2.237`）與 Veeam 主機間網路與 Windows 管理埠暢通，且 Hyper-V 存放虛擬機的磁碟區保留足夠空間（避免建立快照與備份時出現空間不足告警）。

## 執行步驟

### 1. 選用（僅限實驗環境）：在 ESXi 啟用巢狀虛擬化並安裝 Hyper-V

> [!NOTE]
> `vhv.enable` 與 `hypervisor.cpuid.v0` 屬於 ESXi 巢狀虛擬化設定，**僅限測試與實驗室使用**；若 Hyper-V 裝在實體伺服器上請直接跳至步驟 2。

1. 先關閉承載 Hyper-V 的 ESXi 虛擬機電源，透過 SSH 登入 ESXi 主機，切換至該虛擬機資料夾（例如 `/vmfs/volumes/<DATASTORE>/<HYPERV_VM>/`），於 `.vmx` 檔尾加入：

```text
vhv.enable = "TRUE"
hypervisor.cpuid.v0 = "FALSE"
```

2. 啟動該 Windows Server 2012 R2 虛擬機，開啟 **伺服器管理員** → **新增角色及功能**，勾選 **Hyper-V** 角色、指定虛擬交換器使用的網卡與預設儲存路徑，安裝完成後重開機。
3. 開啟 **Hyper-V 管理員** → **虛擬交換器管理員**，建立 **外部** 虛擬交換器（讓客體 VM 共用網卡對外連線），接著建立測試用虛擬機（例如 `win10`，`192.0.2.221`）；若在巢狀虛擬化環境需讓內層 VM 網路正常，於該 VM **設定** → **網路介面卡** → **進階功能** 勾選 **啟用 MAC 位址變更**（MAC spoofing）。

### 2. 在 Veeam 9.5 新增 Hyper-V 主機

1. 開啟 Veeam Console，切換至 **Backup Infrastructure** → **Managed Servers** → 點選 **Add Server** → 選擇 **Microsoft Hyper-V**。
2. 輸入 Hyper-V 主機 IP（`192.0.2.237`）或 FQDN。
3. 類型選擇 **Standalone server**（單機主機），輸入具備管理權限的帳號密碼。
4. 確認檢查結果與元件安裝（Veeam Hyper-V Integration 服務）無誤後點選 **Finish**。

### 3. 建立並執行 Hyper-V 虛擬機備份工作

1. 在 Veeam Console 點選 **Backup Job** → **Hyper-V**，輸入工作名稱（例如 `HyperV-VM-Backup`）。
2. **Virtual Machines**：點選 **Add**，從剛加入的 Hyper-V 主機選取要備份的虛擬機（如 `win10`）。
3. **Storage**：選擇目標 Backup Repository，設定保留策略。
4. **Guest Processing** 與 **Schedule**：依需求決定是否啟用應用程式感知與排程（測試時可先略過排程），完成精靈。
5. 對該工作按右鍵選 **Start** 執行手動備份，確認結果顯示 **Success**。

### 4. 執行 Hyper-V 整機還原

> [!CAUTION]
> 還原步驟若選擇 **Restore to the original location**，Veeam 會**直接刪除並覆寫原本位置的既有虛擬機**，該機自備份時間點之後的所有變更都會遺失。如僅做演練或需保留原機，請改選 **Restore to a new location, or with different settings** 並另取新名稱。

1. 在 Veeam Console 工具列點選 **Restore** → **Microsoft Hyper-V** → **Entire VM restore**。
2. 點選 **Add VM** → **From backup**，展開備份工作選取目標虛擬機與**還原時間點**。
3. **Restore Mode**：依需求選擇 **Restore to the original location**（會覆寫原機）或 **Restore to a new location, or with different settings**（演練建議）。
4. 填寫或略過 **Restore Reason**，檢閱摘要後點選 **Finish** 開始還原。

## 驗證

1. 確認 Veeam 還原工作狀態顯示 **Success**。
2. 開啟 **Hyper-V 管理員**，確認還原後的虛擬機已出現在清單中，啟動電源並透過主控台確認作業系統與網路連線正常。

## 復原

- **備份工作**：在 Veeam Console 刪除該 Hyper-V Backup Job，並視需要刪除對應備份檔與從 Managed Servers 移除 Hyper-V 主機。
- **覆寫還原**：若選擇原位置覆寫還原，原虛擬機在該備份點之後的未備份變更**無法復原**。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| ESXi 內層安裝 Hyper-V 角色時報處理器不支援虛擬化 | 確認已關機編輯 `.vmx` 加入 `vhv.enable = "TRUE"` 與 `hypervisor.cpuid.v0 = "FALSE"`，並重新冷開機生效 |
| 巢狀 Hyper-V 內層 VM 無法對外連線 | 確認外層 ESXi 虛擬交換器安全性設定允許混雜模式／偽造傳輸，且 Hyper-V VM 已勾選「啟用 MAC 位址變更」 |
| Hyper-V 備份時跳出磁碟空間告警 | 確認 Hyper-V 存放虛擬機與檢查點（Checkpoint）的磁碟區留有足夠可用空間 |
