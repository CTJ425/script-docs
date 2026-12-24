---
title: FortiGate 設定備份與 FortiOS 升級
description: 備份與還原 FortiGate 設定、依升級路徑更新單機與 HA 叢集韌體、管理自動更新，並涵蓋降版與救援。
status: draft
appliesTo: [Fortinet FortiOS 8.0.3]
updated: 2026-12-24
source:
  - title: FortiGate / FortiOS 8.0.3 Administration Guide
    url: https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/954635/getting-started
tags: [fortinet, fortigate, fortios, firewall, upgrade, backup]
---

## 適用版本

本頁以 FortiOS 8.0.3 的畫面為準，舊版的選單名稱可能不同。

- 韌體有兩種標記：**Mature** 只含修正，**Feature** 含新功能。正式環境優先選 Mature。
- 支援合約要有效才能升級。合約過期或版本已終止支援時，系統會強制更新到同一小版本的最新修補版。
- 查目前版本，`.M` 是 Mature，`.F` 是 Feature：

```text
get system status
```

## 維護

### 備份設定

升級與大改設定前都要備份。GUI：右上角帳號選單 **Configuration > Backup**。

| 保護方式 | 說明 |
| --- | --- |
| Encrypt entire configuration file | 整份加密，建議用這個 |
| Encrypt sensitive information only | 只加密密碼與憑證，方便比對差異 |
| Mask sensitive information | 遮蔽敏感資訊，**不能用來還原**，只適合給支援人員 |

加密密碼要另外保管，忘記就無法還原。CLI 可以備份到 SFTP、SCP 等伺服器，語法見[原文](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/702257/configuration-backup-and-restore)。密碼會留在指令紀錄，避免在共用的終端機使用。

還原從 **Configuration > Restore** 上傳檔案。還原全域設定會**重新開機**，要排停機時段。

### 升級前檢查

1. 用 [Upgrade Path Tool](https://docs.fortinet.com/upgrade-tool) 查機型與版本的升級路徑。
2. 讀目標版本的 Release Notes，特別是「Upgrade information」與已知問題。
3. 有 FortiManager、FortiAnalyzer、FortiSwitch、FortiAP 時，確認版本相容。
4. 備份設定，準備好主控台連線，並安排維護時段。
5. HA 叢集先確認已同步：

```text
get system ha status
```

### 升級韌體

1. **System > Firmware & Registration**，選 FortiGate，按 **Upgrade**。
2. 在 **Recommended**、**All Upgrades** 或 **File Upload** 選版本。
3. 跨多個版本時，選 **Follow upgrade path**，系統會自動依序升級與重新開機。

> [!CAUTION]
> 不要選 **Directly update**。略過升級路徑可能**遺失設定**。

4. 選時間與備份的加密方式，按 **Confirm and Backup Config**。瀏覽器會下載一份設定備份，請確認有存下來。
5. 等設備重新開機。

不能上網的設備可以用 TFTP：

```text
execute ping 192.0.2.20
execute restore image tftp <檔名> 192.0.2.20
```

升級後確認版本、介面、路由、VPN、政策與紀錄都正常，再更新特徵碼：

```text
get system status
execute update-now
```

### 升級 HA 叢集

操作方式和單機相同，在主要節點上執行即可。預設是不中斷升級：先升所有次要節點，切換主要節點，最後升原本的主要節點。

- 過程會切換主要節點，正在進行的部分連線仍可能受影響，不要在尖峰時段做。
- `upgrade-mode simultaneous` 會同時升級所有節點，較快但會**中斷服務**。確認目前設定：

```text
show full-configuration system ha | grep upgrade-mode
```

升級後再看一次 `get system ha status`，所有節點版本要相同且已同步。

### 自動更新

自動更新**預設開啟**，只在同一小版本內更新修補版，預設發現新版 3 天後、在凌晨 2 到 4 點之間執行並重新開機。

要自己掌控時間就關閉它，但必須另外建立定期更新的流程，否則會漏掉安全修補：

```text
config system fortiguard
    set auto-firmware-upgrade disable
end
```

查看是否已排定更新：

```text
diagnose test application forticldd 13
show system federated-upgrade
```

由 FortiManager 管理或加入 Security Fabric 的設備，不能啟用自動更新。

### 降版與救援

原廠不建議降版。降版後備份可能無法還原，而且 HA 叢集會**同時**降版而中斷服務。真的需要時，在升級精靈的 **All Downgrades** 選版本，並準備好與該版本相符的舊設定檔。

升級後無法開機或一直重新開機時，從主控台中斷開機程序，用 TFTP 重裝韌體。這會**還原出廠設定**，之後要用備份還原。步驟見 [Installing firmware from system reboot](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/556915/installing-firmware-from-system-reboot)。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 沒有新版可選 | 檢查支援合約與 FortiGuard 連線：`diagnose test update info contract`。 |
| 設備在半夜自己重新開機 | 可能是自動更新，查事件紀錄與排程。 |
| 升級後少了部分設定 | 多半沒依升級路徑。用升級前的備份與舊版韌體還原，再照路徑重做。 |
| HA 升級後不同步 | 確認每台版本相同，再比對 `get system ha status`。 |
| 備份檔無法還原 | 密碼錯誤、檔案是遮蔽版本，或設備機型與韌體版本不符。 |

## 原廠文件

- [Upgrading individual devices](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/596131/upgrading-individual-devices)、[Upgrading FortiGates in an HA cluster](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/247944/upgrading-fortigates-in-an-ha-cluster)
- [Configuration backup and restore](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/702257/configuration-backup-and-restore)
- [Automatic firmware upgrades](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/369092/enabling-automatic-firmware-upgrades)、[Firmware maturity levels](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/173707/firmware-maturity-levels)
- [Downgrading firmware](https://docs.fortinet.com/document/fortigate/8.0.3/administration-guide/929924/downgrading-individual-device-firmware)
