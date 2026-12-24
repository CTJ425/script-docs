---
title: Arcfra AECP 6.3 安裝後基礎設定
description: 依 Arcfra AECP 6.3（ACOS 6.3.0／AOC 4.9）官方文件完成授權更新、VM 網路、叢集 CPU 相容性、VirtIO／Arcfra VMTools、巡檢任務與 SMTP 告警設定。
status: draft
appliesTo: [Arcfra Enterprise Cloud Platform 6.3, ACOS 6.3.0 (AVE), AOC 4.9, Arcfra Inspector 1.2.4]
updated: 2026-12-24
source:
  - title: Arcfra AOC 4.9 Updating the License Code
    url: https://docs.arcfra.com/platform/6.3/management/operation-center/4.9/systen_configurations/aoc_user_guide/aoc_user_guide_098
  - title: Arcfra ACOS 6.3.0 Creating a VM Network
    url: https://docs.arcfra.com/platform/6.3/management/cloud-operating-system/6.3.0/managing_acos_clusters/acos_administration_guide/acos_administration_guide_111
  - title: Arcfra ACOS 6.3.0 Setting CPU Compatibility for All VMs
    url: https://docs.arcfra.com/platform/6.3/management/cloud-operating-system/6.3.0/managing_virtual_machines/acos_administration_guide/acos_administration_guide_048
  - title: Arcfra ACOS 6.3.0 Installing Windows OS & VMTools on a VM
    url: https://docs.arcfra.com/platform/6.3/management/cloud-operating-system/6.3.0/managing_virtual_machines/acos_administration_guide/acos_administration_guide_022
  - title: Arcfra AOC 4.9 Managing Alerting & SMTP Email Notification
    url: https://docs.arcfra.com/platform/6.3/management/operation-center/4.9/managing_alert/aoc_user_guide/aoc_user_guide_021
  - title: Arcfra Inspector 1.2.4 Creating an Inspection Task
    url: https://docs.arcfra.com/platform/6.3/operation/arcfra-inspector/1.2.4/arcfra_inspector_operation_and_maintenance/user_guide_05
  - title: Arcfra ACOS 6.3.0 Routine Checks
    url: https://docs.arcfra.com/platform/6.3/operation/cloud-operating-system/6.3.0/operations_and_maintenance/acos_operation_maintenance/acos_operation_maintenance_02
tags: [arcfra, aecp, acos, aoc, post-install]
---

ACOS 6.3.0 叢集與 AOC 完成部署後，正式建立業務虛擬機前應先在 AOC 完成授權更新、VM 業務網路、叢集 CPU 相容性、VirtIO／Arcfra VMTools 準備、巡檢與 SMTP 告警通知設定。

## 適用範圍

- **適用**：已部署並納管於 AOC 的 AECP 6.3（ACOS 6.3.0 AVE）叢集，執行上線前基礎設定。
- **不適用**：仍處於底層安裝階段的環境（先見 [部署 Arcfra ACOS 叢集與 AOC](./aecp-install.md)）。
- **變更內容**：更新 AOC 軟體授權碼、建立 VM 業務網路、設定叢集級 CPU 相容模式、準備 VirtIO ISO 與 Arcfra VMTools、設定 SMTP 告警與執行巡檢。
- **所需權限**：AOC 系統管理員權限。
- **服務影響**：新上線叢集調整授權、建立網路與告警均不影響既有服務；若日後變更已有運行中 VM 的叢集 CPU 相容性模式，須留意 VM 重啟或熱遷移相容限制。

## 事前準備

1. 確認 ACOS 叢集已成功納管於 AOC 且首次登入預設密碼均已變更。
2. 備妥以下資訊與檔案：
   - 向原廠取得之正式 **Software License Code**（若需由試用版切換為訂閱授權或延長效期）。
   - VM 業務網路之 VLAN ID 與 MTU 規劃（須確認對應虛擬分散式交換器 VDS 與交換器埠已放行該 VLAN）。
   - Windows 客體系統所需的 **VirtIO 驅動 ISO**（如 `virtio-win`）與 **Arcfra VMTools** 安裝映像（上傳至 AOC Content Library）。
   - 內部 SMTP 伺服器位址、連接埠與告警收件人信箱。

## 執行步驟

### 1. 更新軟體授權碼（License）

1. 登入 AOC，進入 **System configuration** → 左側選取 **Software license**。
2. 將原廠提供的新授權碼貼入 **New license code** 輸入欄（切勿將授權碼提交至公開紀錄或版本庫），點選輸入欄外的空白處載入新授權資訊。
3. 確認載入的授權資訊無誤後，點選 **Update** 完成授權更新。

### 2. 建立 VM 業務網路

1. 在 AOC 叢集頁面選取目標 ACOS 叢集，點選右上角 **Create** → **Create VM network**。
2. 填入網路名稱、選擇所屬的虛擬分散式交換器（VDS）。
3. 選取 **VLAN type** 並填入 **VLAN ID**，設定對應的 **MTU** 後確認建立。

### 3. 設定叢集級虛擬機 CPU 相容性

1. 進入目標 ACOS 叢集的 **Settings** 頁面，設定叢集內所有 VM 的 **CPU compatibility**：
   - **Host passthrough**：直接將實體主機 CPU 型號透傳給 VM，效能最佳；但**僅允許在相同 CPU 型號的主機之間熱遷移（Hot migration）**。
   - **相容／指定 CPU 世代模式**（異質 CPU 節點環境）：限制暴露給 VM 的共同指令集以確保跨節點熱遷移；所選 CPU 世代**不可高於叢集中任何一台實體主機的 CPU 世代**，**建議直接採用系統建議值**（預設為與叢集內所有主機相容的最高 CPU 世代）。
   - **生效時機**：對目前執行中的 VM，CPU 相容性變更不會立即生效，須待該 VM **下次開機或觸發 HA 時才生效**。

### 4. 上傳 VirtIO ISO 與規劃 Arcfra VMTools 安裝

1. 在 AOC 的 **Content library** 上傳受支援版本的 `virtio-win` ISO（Windows 虛擬機安裝階段掛載使用）及作業系統安裝映像。**ACOS 6.3.0 最高支援 `virtio-win-0.1.229`**，切勿使用更新版本或測試版，否則可能造成驅動安裝失敗或磁碟／網路 I/O 問題。
2. 依官方建議，於支援的 Windows 客體系統（如 Windows Server 2012 R2 以上，Scenario 1 採 VIRTIO／SCSI 系統碟匯流排）完成 OS 安裝後，掛載並安裝 **Arcfra VMTools**——安裝程式會自動佈署網卡與記憶體氣球（balloon）等驅動，同時提供資源監控與檔案系統一致快照能力。

### 5. 設定 SMTP 告警通知

> [!NOTE]
> 官方建議**同時在叢集內建基礎監控（in-cluster）與 Observability 服務設定告警通知**，如此即使 Observability 服務異常，系統仍可透過基礎監控發送告警信。

1. 在 AOC **System configuration** 先完成 **SMTP server** 設定並測試連線。
2. 進入 **Alert** 管理頁設定通知規則與收件人，確認同時啟用觸發（triggered）與解除（resolved）的郵件通知（視需要另設 Webhook）。

### 6. 執行系統巡檢與日常健康確認

1. 若已部署 **Arcfra Inspector**，建立並執行一次完整巡檢任務（**Creating an inspection task**），檢視巡檢報告與風險清單，確認無高風險異常。
2. 於 AOC 主頁依序檢視叢集、主機硬體健康狀態與 **Unresolved alerts** 清單。

## 驗證

1. 在 AOC **System configuration > Software license** 確認授權狀態與到期日已正確更新。
2. 建立一台測試 VM，掛載剛建好的 VM 網路並安裝 **Arcfra VMTools**，確認 VM 網路連通、AOC 正確回報客體 IP 與效能指標，且可在主機間依所設 CPU 相容性規則完成遷移測試。
3. 確認 **SMTP** 測試告警信已送達收件人信箱，且巡檢報告與 **Alerts** 頁面無未解決的嚴重告警。

## 復原

- VM 網路若尚未指派給任何 VM，可直接於 AOC 編輯或刪除；SMTP 通知規則與 CPU 相容性設定皆可於 AOC 介面隨時調整。
- 已套用的正式軟體授權碼無法透過介面「退回」舊授權，若有異常須聯繫 Arcfra 技術支援重新核發。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| Windows VM 安裝系統時找不到硬碟 | 掛載 `virtio-win` ISO 載入對應儲存驅動，或安裝完成後補裝 **Arcfra VMTools** 以自動安裝網卡與記憶體驅動 |
| VM 在不同世代 CPU 主機間無法熱遷移 | 檢查叢集 Settings 的 CPU 相容性；`Host passthrough` 僅允許相同 CPU 型號主機間熱遷移 |
| Observability 異常時收不到告警信 | 依官方建議同時在叢集內建基礎監控與 Observability 兩處設定 SMTP 告警通知 |
