---
title: F5 BIG-IP HA 雙機系統軟體升級
description: 依 F5 官方升級指南（K84554955、K13845、K7727）執行 BIG-IP HA 升級：確認升級路徑與授權 Service Check Date、備份 UCS、先升 Standby 節點、切換驗證及由原開機磁區退回。
status: draft
appliesTo: [F5 BIG-IP 17.1.x / 17.5.x / 21.1.x (HA Device Group)]
updated: 2026-12-24
source:
  - title: F5 K84554955 Overview of BIG-IP system software upgrades
    url: https://my.f5.com/manage/s/article/K84554955
  - title: F5 K13845 Overview of supported BIG-IP upgrade paths
    url: https://my.f5.com/manage/s/article/K13845
  - title: F5 K7727 License activation may be required before a software upgrade for BIG-IP
    url: https://my.f5.com/manage/s/article/K7727
tags: [f5, big-ip, ha, upgrade, network]
---

升級 F5 BIG-IP HA 雙機群組時，必須先核對升級路徑與授權的 Service Check Date、將 UCS 組態備份移存到遠端，再**先升級 Standby 節點並安裝至非使用中的開機磁區（Boot Volume）**，確認切換後流量正常，才升級原 Active 節點。

## 適用範圍

- **適用**：F5 BIG-IP HA（Active／Standby）裝置群組（硬體設備或 Virtual Edition），執行軟體更新（Update）或跨版升級（Upgrade）。
- **不適用**：vCMP Host／Guest 複合升級（須額外依 K14088 確認 Host／Guest 相容性與升級順序），或已過 EoL 的舊版未經中繼升級直接跳升（如 15.1.x／16.1.x 已 EoL，升至 21.x 須先在 17.1.x 以上）。
- **變更內容**：重新啟用授權更新 Service Check Date、匯出 UCS 備份、上傳並校驗 ISO、安裝新版本至非使用中磁區、切換重開與 HA 容錯移轉。
- **所需權限**：BIG-IP `admin`（Configuration utility）與 `root`／`tmsh` SSH 權限，以及透過 Serial Console 連線至兩台設備的備援存取權。
- **服務影響**：**重新啟用授權（Reactivate License）會觸發組態重新載入並暫時中斷所有流量處理**（在 Active 機台執行更可能引發非預期 HA 切換），因此**不可在 Active 機台執行授權重啟**，須排進維護時段內在機台處於 Standby 時才執行（先處理第一台 Standby，另一台待切換成為 Standby 後才做）。依序升級 Standby → 切換 → 升級原 Active 可維持服務持續性，但切換瞬間既有長連線仍可能短暫重連；若在未更新授權前跨大／小版本升級，重開後將無法載入組態。

## 事前準備

1. **確認支援版本與升級路徑（K13845／K84554955）**：
   - F5 建議升級至現行受支援分支最新維護／修正版（如 BIG-IP 21.1.x、17.5.x 或 17.1.x；15.1.x 與 16.1.x 已達 EoL）。
   - 依 K13845 核對直接升級路徑：例如升級至 **BIG-IP 21.x** 須從 **17.1.x 以上**；升級至 **BIG-IP 17.x** 須從 **15.1.x 以上**。同時依 K9476 確認硬體平台相容性。
2. **檢查 Service Check Date 並重新啟用授權（K7727）**：
   - 跨大版本或跨小版本升級重開機時，BIG-IP 會比對新版內建的 License Check Date 與授權檔的 **Service Check Date**；若過舊或缺失，**系統重開後會無法載入組態**。先在兩台節點檢查目前授權的 Service Check Date：

```bash
tmsh show sys license | grep "Service Check Date"
```

   - F5 建議所有升級或更新前皆先**重新啟用授權（Reactivate License）**以更新 Service Check Date。

> [!WARNING]
> **重新啟用授權會重新載入組態並暫時中斷所有流量處理，切勿在 Active 機台上執行**（可能觸發非預期 Failover 切換）。務必將重新啟用授權排進維護時段：**先只對目前為 Standby 的第一台重新啟用授權**；另一台（原 Active）留待步驟 3 切換完成、成為 Standby 後，再於步驟 4 升級前重新啟用授權。

3. **調整 HA 升級前設定並備妥 Serial Console（K84554955）**：
   - **停用 Automatic Sync**：在 **Device Management > Device Groups** 檢視並記下原本的 Sync Type，升級前先停用裝置群組的 **Automatic Sync**（避免兩台版本不同時同步失敗），待兩台都升級完成後改回原值。
   - **停用內部／HA VLAN 的 VLAN fail-safe**：若有啟用 **VLAN fail-safe**，升級前先在內部／HA 通訊用 VLAN 停用，否則可能觸發 fail-safe 讓 Active 流量切到正在升級的機台造成中斷；升級完成後改回原值。
   - 備妥 **Serial Console**，以便升級後若網路失聯仍可進機台排錯或切回原磁區。
   - 確認 HA 群組於升級期間使用 **Network Failover**，且變更前兩台組態已處於 **In Sync** 狀態。
4. **下載 ISO 並驗證 MD5、建立 UCS 備份**：
   - 從 MyF5 下載目標 ISO 與對應 `.md5` 檔並驗證完整性。
   - 在**兩台** BIG-IP 各自建立 **UCS（User Configuration Set）** 備份（**System > Archives > Create** 或 `tmsh save /sys ucs <檔名>.ucs`），並下載移存到安全的遠端位置。

## 執行步驟

### 1. 在 Standby 節點檢視開機磁區並上傳映像

1. 確認目前哪一台為 **Standby** 節點（**Device Management > Overview**），**先只操作 Standby 節點**。
2. 檢視現有軟體磁區狀態，挑選一個**非使用中（inactive）**的目標磁區（如 `HD1.2`；**不可安裝在目前使用中的磁區**）：

```bash
tmsh show /sys software status
```

3. 透過 Configuration utility（**System > Software Management > Image List**）上傳並匯入目標 BIG-IP ISO 映像檔。

### 2. 安裝新版本至 Standby 節點的非使用中磁區並重開機

1. 在 **System > Software Management > Image List** 選取目標映像點選 **Install**，指定剛選好的非使用中磁區（既有非使用中磁區可覆寫，或建立新磁區名稱；安裝程序會自動將當下使用中磁區的組態匯入新磁區）。
2. **確認 `Install Configuration` 設定（K84554955）**：若在安裝完成後、重開至新磁區之前**又修改過組態**，新磁區不會自動包含這些事後變更；須進入 **System > Software Management > Boot Locations > \<boot location name\>** 將 **Install Configuration** 設為 **Yes**（並指定來源磁區）才會重新匯入；若期間未再修改組態則維持 **No**。
3. **（非 VIPRION 建議）先設 Standby 為 Force Offline**：等待安裝進度達 100% 後、重開至新磁區前，將 Standby 節點設為 **Force Offline**（避免重開過程中意外搶占 Active 影響業務），再切換至 **System > Software Management > Boot Locations** 點選 **Activate** 或執行：

```bash
tmsh reboot volume <volume>
```

4. 等待 Standby 節點以新版本開機完成並確認授權與組態正常載入（此時該機台仍維持 Force Offline）。在**兩台 BIG-IP** 皆執行以下指令，確認兩台對 Active／Standby 與流量群組角色認知一致後，再解除 Standby 的 Force Offline：

```bash
tmsh show cm traffic-group
```

### 3. 驗證 Standby 並強制切換流量至已升級節點

> [!WARNING]
> 執行強制切換（Force to Standby）會將線上業務流量交由剛升級完成的節點接手；請先確認該節點所有 Virtual Server、Pool、憑證與路由皆已正確載入，且位於維護時段內。

1. 在原本的 **Active** 節點執行容錯移轉（**Device Management > Devices > \<本機\> > Force to Standby**），讓已升級完成的節點接手成為 **Active**。
2. 立即驗證核心業務流量、Virtual Server 狀態、Pool Member 健康檢查與日誌均正常運作。

### 4. 升級原 Active（現已轉為 Standby）節點

確認業務在已升級節點穩定運作後，對這台現已轉為 **Standby** 的節點先執行**重新啟用授權（K7727）**以更新 Service Check Date，接著完整重複步驟 1 與步驟 2（上傳 ISO、安裝至非使用中磁區、依需求設 Force Offline、重開至新磁區並以 `tmsh show cm traffic-group` 確認後解除 Force Offline）。

## 驗證

1. 在兩台節點確認運作版本與開機磁區皆已切換至目標版本：

```bash
tmsh show /sys software status
```

預期結果：兩台節點目標磁區皆顯示為 `active` 且為目標版本號。

2. 於 **Device Management > Overview** 確認 HA 狀態正常（一台 `Active`、一台 `Standby`），執行組態同步使兩台恢復 **In Sync**，並**將事前停用的 Automatic Sync 與 VLAN fail-safe 依原記錄值改回**。
3. 抽測各主要 Virtual Server 業務連線與監控告警皆正常。

## 復原

BIG-IP 將新舊版本分別安裝在不同的 Boot Volume（原開機磁區未被覆寫），若升級後發生異常需要退回：

1. **退回前先收集診斷資料（K84554955）**：在異常機台執行 `qkview` 產出 **QKView** 診斷檔並留存相關系統日誌，否則直接退回舊磁區後將難以追查失敗根因。

```bash
qkview
```

2. 若已切換流量到新版本節點，先強制切回仍在舊版本的另一台節點（若兩台皆已升級，則逐台退回）。
3. 在需要退回的節點進入 **System > Software Management > Boot Locations**（或透過 Serial Console／`tmsh`），選取**原本舊版本所在的開機磁區**重新啟動：

```bash
tmsh reboot volume <old-volume>
```

4. 若組態有損壞或需還原升級前設定，於退回舊版本後匯入事前移存的 **UCS** 備份檔（**System > Archives**）。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 重開至新版本後顯示組態載入失敗（`Configuration failed to load`） | 常見原因是跨版升級前未重新啟用授權導致 Service Check Date 過舊（K7727）；重新啟用授權並重新載入組態，或先切回原開機磁區 |
| HA 升級期間無法同步組態 | 跨版本期間不可執行 ConfigSync，須等兩台都升級到同一目標版本後再同步 |
| 無法將映像安裝到目標磁區 | 確認選取的是非使用中（inactive）磁區且系統磁碟空間足夠；必要時先刪除過舊未用的磁區 |
