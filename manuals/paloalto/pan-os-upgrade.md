---
title: PAN-OS 升級與降版
description: 規劃 PAN-OS 升級路徑、備份設定、升級單機與 HA 防火牆，並涵蓋降版與常見問題。
status: draft
appliesTo: [Palo Alto Networks PAN-OS 11.1 以上]
updated: 2026-12-24
source:
  - title: PAN-OS Upgrade Guide (11.1 and later)
    url: https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade
tags: [palo-alto, pan-os, firewall, upgrade, ha]
---

這一頁說明直接在防火牆上升級。由 Panorama 統一派送、VM-Series for NSX 與 NGFW Cluster 的流程不同，請看原文。

## 適用版本

可以用 Skip Software Version 略過中間版本，不必逐版安裝：

| 目前版本 | 最遠可直接升到 |
| --- | --- |
| 10.1 | 11.1 |
| 10.2 | 11.2 |
| 11.0、11.1、11.2 | 12.1 |
| 12.1、12.2 | 之後的版本 |
| 10.0 以前 | 先逐版升到 10.1，每版都裝最新維護版並重新開機 |

可直接升到的版本會隨新版變動，動手前以[升級路徑表](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade/upgrade-pan-os/upgrade-the-firewall-pan-os/determine-the-upgrade-path)為準。版本優先選標示為 **preferred** 的。

## 維護

### 升級前檢查

- 設備已註冊、授權有效，磁碟空間足夠：

  ```text
  show system disk-space
  request system software info preferred
  ```

- 讀過路徑上**每一個版本**的 Release Notes 與 Upgrade/Downgrade Considerations。
- 內容更新（Applications and Threats）達到目標版本要求的最低版本。
- 外掛程式的版本受目標版本支援。升到 11.1 或 11.2 時，**沒先下載支援的外掛版本會被擋下**；12.1 起會隨映像檔一起下載。
- 使用 GlobalProtect 時，確認用戶端版本達到最低要求，否則使用者會連不上 VPN。
- 憑證符合新標準：RSA 至少 2048 位元或 ECDSA 至少 256 位元，雜湊至少 SHA-256。不合格的先準備重新簽發。
- SD-WAN 要先升 hub，再升 branch。
- 有用 WildFire appliance 的，先升它。

### 備份設定

**每一台**都要做，HA 的兩台也不例外：

1. **Device > Setup > Operations > Export named configuration snapshot**，選 `running-config.xml`，存到防火牆以外的地方。
2. **Device > Support > Generate Tech Support File**，出問題時可以給原廠比對。

設定檔與 tech support 檔都含有敏感資訊，要限制存取。

### 升級單機

> [!WARNING]
> 升級期間會中斷流量，而且途中斷電可能讓設備無法使用。請排定停機時段並確認電源可靠，同時準備好主控台連線。

1. **Device > Dynamic Updates**，下載並安裝需要的內容更新。
2. **Device > Software > Check Now**，下載目標版本。跳版升級時，也依畫面要求下載中間的基礎映像。設備不能上網時，從支援網站下載後用 **Upload** 上傳。
3. 按 **Install**，完成後重新開機。
4. 登入後確認版本，並在 **Monitor > Session Browser** 看到新的連線。

有啟用 User-ID 時，升級後對應表會清空重建。確認補齊後再放行流量：

```text
show system info
show user ip-user-mapping all
show user group list
```

### 升級 HA

先把主要節點暫停，讓流量切到另一台。這也順便驗證故障切換正常。

1. 兩台都完成備份與內容更新，確認 HA 狀態正常且設定已同步。
2. 在其中一台關閉搶占：**Device > High Availability > Election Settings**，取消 **Preemptive** 並 Commit。
3. 在 active（或 active-primary）那台，**Operational Commands > Suspend local device for high availability**。確認另一台已接手。
4. 在暫停的這台安裝新版並重新開機。
5. 選 **Make local device functional for high availability**，等 **Dashboard** 的 High Availability 顯示設定已同步。
6. 對第二台重複第 3 到 5 步。
7. 恢復搶占設定並 Commit。

> [!CAUTION]
> 第一台沒有恢復正常並同步之前，不要動第二台，否則會兩台都無法服務。

確認：

```text
show high-availability state
show session all
show high-availability interface ha2
```

active/passive 架構只有 active 會處理流量。HA2 的計數器應持續增加。

### 降版

同一功能版本內（例如 11.1.6 降到 11.1.4），直接選舊版 **Install** 再重新開機，不必還原設定。

> [!CAUTION]
> 降到**較舊的功能版本**（例如 11.1 降到 10.2）會回到當初升級前的設定，之後做的變更全部消失。先匯出目前設定。

1. 匯出目前設定。
2. **Device > Software** 下載並安裝目標版本。11.1 要降到 10.1 時，目標至少要是 10.1.3。
3. 在 **Select a Config File for Downgrading** 選升級時自動存下的 `autosave-<版本>`。
4. 重新開機並確認設定。

原文對 11.1 降版是否一律要先經過 10.1 的說明不夠清楚，跨功能版本降版前請先向原廠確認路徑。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| **Check Now** 沒有清單 | 在 **Device > Troubleshooting** 測試 Update Server Connectivity，檢查管理介面的 DNS 與路由。 |
| 升到 11.1／11.2 被擋下 | 沒有先下載目標版本支援的外掛程式。 |
| 升級後憑證相關功能失敗 | 憑證不符合 OpenSSL Security Level 2，重新簽發。 |
| 以使用者為條件的政策暫時失效 | User-ID 還在重建對應表。 |
| 升級後 HA 不同步 | 兩台版本不同時的暫時狀態；兩台都升完仍不同步，再查 HA 連線與內容版本。 |

## 原廠文件

- [PAN-OS Upgrade Guide](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade)、[Upgrade checklist](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade/upgrade-pan-os/pan-os-upgrade-checklist)
- [Upgrade a standalone firewall](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade/upgrade-pan-os/upgrade-the-firewall-pan-os/upgrade-a-standalone-firewall)、[Upgrade an HA pair manually](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade/upgrade-pan-os/upgrade-the-firewall-pan-os/upgrade-an-ha-firewall-pair/manual-upgrade)
- [Downgrade to a previous feature release](https://docs.paloaltonetworks.com/pan-os/11-1/pan-os-upgrade/upgrade-pan-os/downgrade-pan-os/downgrade-a-firewall-to-a-previous-feature-release)
