---
title: VMware Live Site Recovery 9 災難復原
description: 部署與配對兩站的 Site Recovery Manager、建立保護群組與復原計畫、定期演練，以及切換、反向保護與切回。
status: draft
appliesTo: [VMware Live Site Recovery 9.0, vSphere Replication 9.0]
updated: 2026-12-24
source:
  - title: VMware Live Site Recovery 9.0 documentation
    url: https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0.html
tags: [vmware, srm, live-site-recovery, disaster-recovery, vsphere-replication]
---

Live Site Recovery 是 Site Recovery Manager（SRM）的新名稱，appliance 仍沿用舊名。它負責**安排切換的流程**；資料由 vSphere Replication 或儲存陣列複寫。複寫沒設好，復原計畫也救不回資料。

## 適用版本

- Live Site Recovery 9.0。vCenter、vSphere Replication 與 SRM 的版本必須互相支援，先查[互通性矩陣](https://interopmatrix.vmware.com/Upgrade)。
- SRM 與 vSphere Replication 版本不相容，會讓 vSphere Client 無法運作。

| 規模 | Appliance 規格 |
| --- | --- |
| 保護不到 1000 台虛擬機 | 2 vCPU、8 GB |
| 超過 1000 台 | 4 vCPU、12 GB |

## 安裝

### 事前準備

- 兩站各有一套 vCenter，彼此以路由相通。**不支援 NAT**。
- 所有元件用完整網域名稱（FQDN），正反解都正確。用短名稱可能造成憑證指紋不符。
- 兩站時間同步。
- 兩站 vCenter 的 SSO 管理者帳號。
- 復原站有足夠的 CPU、記憶體與儲存。
- 受保護的虛擬機都裝好 VMware Tools，才能正常關機並確認啟動完成。

### 部署兩站

以下每一步都要在**兩站**各做一次：

1. 使用 vSphere Replication 時，先部署它的 appliance，並註冊到該站的 vCenter。
2. 從 ISO 的 `bin` 目錄，用 **Deploy OVF template** 部署 `srm-va_OVF10.ovf`。設定固定 IP、FQDN、NTP 與密碼。
3. 開機後，瀏覽器開 `https://<appliance FQDN>`，以 `admin` 登入管理介面。
4. **Summary > Configure appliance**，填入該站的 vCenter 與 SSO 帳號。

> [!IMPORTANT]
> 使用 Enhanced Linked Mode 時，清單會同時出現兩站的 vCenter，要選**本站**的那台。設定完成後不能更換。兩站的站台名稱要不同，extension ID 則要相同。

5. 使用陣列複寫時，安裝儲存廠商的 SRA，並設定 array manager。

### 配對站台

在 vSphere Client 開 **Site Recovery > Open Site Recovery > New Site Pair**，輸入另一站的 vCenter 位址。位址要和當初註冊時填的**完全相同**。

### 設定保護

進入站台配對的 **View Details**，依序設定：

1. **對應（Mappings）**：網路、資料夾、運算資源。順便設好反向對應，之後切回才用得到。
2. **Placeholder datastore**：兩站都要設。它必須讓叢集內所有主機看得到，不能是陣列複寫的 datastore，最好也不要和 vSphere Replication 的目的地共用。
3. **複寫**：替虛擬機設定 vSphere Replication 與 RPO，或確認陣列複寫正常。
4. **Protection group**：把要一起切換的虛擬機放在同一組。狀態要是 `OK`；若是 `Not Configured`，代表對應沒套用成功。
5. **Recovery plan**：選保護群組與測試網路，再設定開機順序與 IP 變更。測試網路要用**隔離的網路**，否則演練的虛擬機會和正式環境衝突。

建議把「測試」與「執行」復原計畫的權限分給不同角色，避免誤按。

## 維護

### 演練

演練使用快照與測試網路，不影響正式環境，也不中斷複寫。至少每季做一次，環境有重大變更後也要做。

1. 對復原計畫選 **Test**，勾選 **Replicate recent changes to recovery site**。
2. 在 **Recovery Steps** 看進度，並請應用程式負責人實際驗證。
3. 選 **Cleanup**。沒清理完，之後**不能執行真正的切換**。有錯誤就排除後重做，最後才用 **Force Cleanup**。
4. 匯出歷史報告，記下實際花費的時間。

### 切換

| 類型 | 用在 | 遇到錯誤時 |
| --- | --- | --- |
| **Planned Migration** | 兩站都正常的計畫性搬遷。先正常關機並做最後同步，不遺失資料 | 停下來等你處理 |
| **Disaster Recovery** | 原站故障。使用最近一次複寫的資料，可能遺失 RPO 之內的變更 | 繼續執行 |

> [!CAUTION]
> 執行復原計畫會改變兩站的設定並停止複寫，要花很多時間才能還原。沒演練過的計畫不要執行。只有災難時才選 Disaster Recovery。

1. 對復原計畫選 **Run**，勾選確認並選擇類型。
2. 在 **Recovery Steps** 看進度，處理提示與錯誤。
3. 確認應用程式正常，再更新 DNS 或負載平衡。
4. 保存歷史報告。

Disaster Recovery 之後若原站恢復，兩站可能同時有相同的虛擬機在執行。先不要讓使用者連回原站，**對同一個計畫再執行一次 Planned Migration**，讓它關閉原站的虛擬機。

### 反向保護與切回

1. 確認原站的 vCenter、ESXi 與 SRM 都恢復，而且復原計畫的**所有步驟都成功**。災難切換後，必須先完成上一節的 Planned Migration。
2. 對復原計畫選 **Reprotect**，方向會反過來。這個動作不能取消。
3. 等複寫同步完成，查歷史報告有沒有錯誤。計畫顯示 `Ready` 不代表沒有錯誤。
4. 執行一次 **Test** 與 **Cleanup**。
5. 用 **Planned Migration** 切回原站，再做一次 **Reprotect** 恢復原本的保護方向。

原站永久損毀時無法 Reprotect，要重新安裝並重新配對。

### 升級

開始前確認所有復原計畫是 `Ready`、保護群組是 `OK`、沒有未完成的清理。再備份內嵌資料庫、匯出設定，並記下 Advanced Settings。

**先升原站（受保護站）**，復原站保持可用，以防升級失敗時需要切換。每站的順序：

1. vSphere Replication 的額外伺服器，再來是它的 appliance
2. SRM
3. SRA（使用陣列複寫時）
4. vCenter
5. ESXi

兩站都升完後，檢查站台連線、保護群組與復原計畫，並做一次演練。最後才升級虛擬機的 VMware Tools 與虛擬硬體。Enhanced Linked Mode 環境不要同時升級兩套 vCenter 下的元件。

vCenter 版本太舊、不支援新版 SRM 時，順序會不同，要先依互通性矩陣升 vCenter。

## 常見問題

| 現象 | 檢查方向 |
| --- | --- |
| 站台配對失敗 | 兩站之間有 NAT、vCenter 位址和註冊時不同，或憑證與名稱不符。 |
| 保護群組是 `Not Configured` | 缺少網路、資料夾或運算資源的對應。補上後重新套用。 |
| 選不到 **Reprotect** | 復原計畫沒有全部成功，或災難切換後還沒執行 Planned Migration。 |
| 演練時儲存變慢 | 演練會建立快照，增加延遲。避開尖峰時段。 |
| 演練的虛擬機連不到彼此 | 預設的隔離測試網路不跨主機，要改用專用的測試 VLAN。 |

## 原廠文件

- [VMware Live Site Recovery 9.0](https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0.html)
- [System requirements](https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0/overview/site-recovery-manager-system-requirements.html)、[Order of upgrading](https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0/overview/upgrading-srm/order-of-upgrading-vsphere-and-srm-components.html)
- [Protecting your environment](https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0/how-do-i-protect-my-environment.html)、[Preconditions for reprotect](https://techdocs.broadcom.com/us/en/vmware-cis/live-recovery/live-site-recovery/9-0/how-do-i-protect-my-environment/reprotecting-virtual-machines-after-a-recovery/preconditions-for-performing-reprotection.html)
