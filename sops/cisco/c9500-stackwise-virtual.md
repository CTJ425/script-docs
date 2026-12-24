---
title: 設定 Cisco Catalyst 9500 StackWise Virtual（SVL）
description: 依 Cisco IOS XE 26.x 與 17.18 官方文件將兩台 Catalyst 9500／High Performance 交換器組成 StackWise Virtual，含事前檢查、預先 renumber、Fast Hello DAD、ePAgP、SVL 全斷復原與解除流程。
status: draft
appliesTo: [Cisco Catalyst 9500, Cisco Catalyst 9500 High Performance, Cisco IOS XE 17.18 / 26.x]
updated: 2026-12-24
source:
  - title: Cisco Catalyst 9500 IOS XE 26.x Configuring Cisco StackWise Virtual
    url: https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst9500/software/release/26-x/configuration_guide/ha/b_26x_ha_9500_cg/configuring_cisco_stackwise_virtual.html
  - title: Cisco Catalyst 9500 IOS XE 17.18 Configuring Cisco StackWise Virtual (PDF)
    url: https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst9500/software/release/17-18/configuration_guide/ha/b_1718_ha_9500_cg/configuring_cisco_stackwise_virtual.pdf
tags: [cisco, catalyst-9500, stackwise-virtual, svl, ha, network]
---

StackWise Virtual（SVL）將兩台支援的 Cisco Catalyst 9500 交換器整合為單一邏輯交換器（單一控制與管理平面）。**部署過程兩台交換器皆必須重新載入（reload）**，請務必安排停機維護時段，並事前接好**兩台交換器的 Console 連線**。

## 適用範圍

- **適用**：Cisco Catalyst 9500 Series（`C9500-24Q`、`C9500-12Q`、`C9500-40X`、`C9500-16X`）與 High Performance Series（`C9500-32C`、`C9500-32QC`、`C9500-24Y4C`、`C9500-48Y4C`）。
- **不適用**：**Cisco Catalyst 9500X Series**（如 `C9500X-28C8D`、`C9500X-60L4D`），原因如下：
  - 9500X 支援動態增減 SVL 與 DAD 鏈路而不必重新載入。
  - 9500X **不受 VLAN 4094 保留限制**。
  - 9500X 更新系統資料庫（而非 ROMMON 變數），且重開機期間會短暫出現過渡性的 `IOSd-BP` 提示列。
- **變更內容**：預先設定交換器編號／優先權、啟用 `stackwise-virtual` 與相同 `domain`、設定至少兩條 SVL 鏈路與獨立 Fast Hello DAD 鏈路，並依原廠步驟分段存檔與重新載入。
- **所需權限**：兩台交換器的 privileged EXEC 與 global configuration 權限，以及實體 Console 存取權。
- **服務影響**：**部署與解除期間兩台皆須重新載入，業務會中斷**；若選用 ePAgP DAD，設定前須關閉對應 port-channel 亦會中斷該通道流量。

## 事前準備

1. **逐項核對原廠必要條件（兩台交換器皆須執行）**：

| 檢查項目 | 必要條件 | 檢查指令（privileged EXEC 模式） |
| --- | --- | --- |
| 同型號、同軟體版本 | 必須完全相同 | `show version` |
| 同授權等級 | 必須相同且為 **Network Advantage**（Network Essentials 不辨識 SVL 指令） | `show license summary` |
| 同 SDM template | 必須完全相同 | `show sdm prefer` |
| 保留 VLAN | **全網不可使用 VLAN 4094**（SVL 內部控制通訊專用） | `show vlan brief` |
| 收發器與直連 | 兩台須**直連**，且**僅支援 Cisco 原廠收發器（Transceiver Modules）** | 實體核對標籤與接線 |

2. **確認 SVL 與 DAD 介面限制**：
   - **所有 SVL 埠必須相同速率**，不可混用（例如不可一條 10G、一條 40G）；**不支援 1G 介面作為 SVL**。
   - 雙速率光模組（如 10/25G、40/100G）會自動連線在最高速率，無法手動降速供 SVL／DAD 使用。
   - **Breakout 埠（含 4x10G 與 QSA）與 sub-interface 不可作為 SVL 或 DAD 鏈路**。
   - **選擇沒有既有業務設定的乾淨介面**：原廠章節「**Example: Configuring StackWise Virtual Link**」（含 C9500 與 C9500X 範例）顯示，對介面下達 `stackwise-virtual link` 時會跳出 `WARNING: All the extraneous configurations will be removed...`，原有設定會在重開機時被清除。
   - 特定型號限制：
     - **`C9500-32C`**：SVL 與 DAD 僅限前面板 **1–16 埠**。
     - **`C9500-32QC`**：SVL 與 DAD 僅限原生預設的 100G／40G 埠（不可用轉換後的埠）。
     - **`C9500-40X`／`C9500-16X` 搭配 `C9500-NM-2Q`（2×40G）**：因速率不同，不可混用固定 downlink 埠與 NM-2Q 的 40G 埠組成同一組 SVL。
   - 規劃**至少 2 條實體 SVL 鏈路**，以及**另外獨立的埠**作為 **Fast Hello DAD** 鏈路（**不可與 SVL 共用**）。
3. **備份兩台交換器設定**：
   - 在兩台各自執行 `write memory`，並將完整的 `show running-config` 輸出保存到 Console 紀錄或外部檔案。
   - **關於第二台介面編號與設定合併**：
     - **原廠文件說明**：獨立運作時兩台預設都是 Switch `1`；組成 StackWise Virtual 後，第二台會變為 Switch `2`，介面編號改為 **`2/0/x`**（例如 `HundredGigE2/0/7`）。
     - **（維運推論，原廠章節未逐字寫明合併規則）**：第二台原本的獨立組態**不會自動合併**至 Active 交換器中，成組後若需要第二台原有的業務介面設定，須依事前備份在 Active 交換器上手動補回（對應到 `2/0/x` 介面）。

## 執行步驟

> [!NOTE]
> 以下所有指令區塊皆**省略 CLI 提示字元**（如 `Device#`、`Device(config)#`），且不含 IOS 不支援的 `#` 註解，請依各段文字標註的 CLI 模式輸入。
> **原廠分段重開與設定儲存機制**：
> - (a) `stackwise-virtual link` 與 `dual-active-detection` 只存在於 running-config（或完全不顯示），**不在 startup-config 裡**。
> - (b) 透過 CLI 或 NETCONF replace 設定 `stackwise-virtual` 與 `stackwise-virtual link <units>` 時，設定會先存入 **CONFD 資料庫**，必須執行 `write memory` 並 `reload` 後才會反映在 IOSd 的 running-config 中（此項官方備註未包含 DAD）。
> - Cisco 官方文件在「設定 `stackwise-virtual`／`domain`」、「設定 `stackwise-virtual link`」與「設定 Fast Hello `dual-active-detection`」三節**各以 `write memory` 與 `reload` 結尾**；本文依原廠順序採分段重開。

### 1. 事前指定交換器編號、優先權與啟用 StackWise Virtual

**務必在組成 Stack 前先指定交換器編號與優先權**：若兩台都維持預設編號 `1`，首次重開成組時其中一台會偵測到衝突，印出 `Configured Switch num conflicts with peer, Changing local switch number to 2 and reloading to take effect` 並**額外自動多重新載入一次**。

- **預定為 Active（Switch 1）的交換器**：

在 privileged EXEC 模式設定較高優先權（預設 `1`，最高 `15`）並進入設定模式：

```text
switch 1 priority 15
configure terminal
```

在 global configuration 模式啟用 SVL 與 `domain`（範圍 `1`–`255`，兩台須相同；以下範例使用 `2`）：

```text
stackwise-virtual
domain 2
end
```

回到 privileged EXEC 模式確認、存檔並重新載入：

```text
show stackwise-virtual
write memory
reload
```

- **預定為 Standby（Switch 2）的交換器**：

> [!WARNING]
> **Switch 2 改號重開後會失去遠端連線**：重開機前本機介面仍是 `1/0/x`，**重開機後介面會全部變成 `2/0/x`**（維運推論，原廠章節未逐字寫明：原本設在 `1/0/x` 的上行與管理介面設定不會跟著自動套用）。**操作前務必接好 Console 並先隔離業務上行，改號後只能透過 Console 操作。**

在 privileged EXEC 模式改號與設定優先權，再進入設定模式：

```text
switch 1 renumber 2
switch 1 priority 10
configure terminal
```

在 global configuration 模式啟用相同的 `domain`：

```text
stackwise-virtual
domain 2
end
```

回到 privileged EXEC 模式確認、存檔並重新載入：

```text
show stackwise-virtual
write memory
reload
```

### 2. 設定至少兩條 StackWise Virtual Link（SVL）

1. 待兩台重開完成並確認已接好 SVL 光纖後，先在**兩台各自**的 privileged EXEC 模式確認實際的交換器編號與介面編號：

```text
show switch
show interfaces status
```

2. 確認 Switch 1 為 `1/0/x`、Switch 2 為 `2/0/x` 後，在各自進入 global configuration 模式將規劃好的乾淨同速率介面加入 SVL（以下以 C9500 High Performance 的 `HundredGigE` 埠為例）：

- **Switch 1**（global configuration 模式設定後回 privileged EXEC 存檔，先不要單獨重開）：

```text
configure terminal
interface HundredGigE1/0/49
stackwise-virtual link 1
exit
interface HundredGigE1/0/50
stackwise-virtual link 1
end
write memory
```

- **Switch 2**（global configuration 模式設定後回 privileged EXEC 存檔）：

```text
configure terminal
interface HundredGigE2/0/49
stackwise-virtual link 1
exit
interface HundredGigE2/0/50
stackwise-virtual link 1
end
write memory
```

3. 確認兩台都已完成 `write memory` 後，**在兩台同時執行重新載入**（不要一先一後各自重開；**SVL 協商建立期間切勿拔插或移動線材**）：

```text
reload
```

> [!NOTE]
> `stackwise-virtual link` 在重開機後只會出現在 **running-config**（不會出現在 startup-config），**不可用查看 startup-config 的方式判斷是否設定成功**。

### 3. 確認 SVL 成組成功後再繼續

在 **Active 交換器**（privileged EXEC 模式）檢查兩台是否已順利組成 Stack：

```text
show switch
show stackwise-virtual link
```

- **必須同時滿足**：`show switch` 顯示兩台皆為 `Ready`（Switch 1 為 Active、Switch 2 為 Standby），且 `show stackwise-virtual link` 所有 SVL 埠皆為 `U`（Up）／`R`（Ready）。
- **未符合就立刻停下來排查實體接線與設定，不要進入步驟 4。**

> [!WARNING]
> 從步驟 2 完成到步驟 4 重開機完成之間，**尚未啟用雙主保護（DAD）**，操作期間請確保 SVL 鏈路穩定。

### 4. 在 Active 交換器設定 Fast Hello Dual-Active Detection（DAD）鏈路

此時兩台已組成單一邏輯交換器，**只需在 Active 交換器上操作一次**。使用未作為 SVL 的獨立實體直連鏈路（以下以 `TwentyFiveGigE` 埠為例）：

在 Active 交換器的 global configuration 模式設定兩台各自的 DAD 埠：

```text
configure terminal
interface TwentyFiveGigE1/0/40
stackwise-virtual dual-active-detection
exit
interface TwentyFiveGigE2/0/40
stackwise-virtual dual-active-detection
end
```

回到 privileged EXEC 模式存檔並重新載入（**此 `reload` 會讓兩台交換器一起重新載入**）：

```text
write memory
reload
```

> [!NOTE]
> 官方明確指出：**`stackwise-virtual dual-active-detection` 設定後不會在交換器設定檔中顯示**，但仍會正常運作；請一律使用 `show stackwise-virtual dual-active-detection` 確認狀態。

### 5. （選用）設定 enhanced PAgP（ePAgP）DAD

> [!WARNING]
> 設定 ePAgP DAD 前必須先關閉對應的 port-channel（`shutdown`），會造成該通道流量中斷。原廠要求 MEC **在兩台成員交換器上都至少要有一個成員埠**，且對端支援 ePAgP 的交換器也必須設為同一個 PAgP channel-group，同時將 stack MAC 持久計時器設為無限（`stack-mac persistent timer 0`）。

於 Active 交換器的 global configuration 模式設定（將介面與 port-channel 編號換成實際 MEC 成員埠）：

```text
configure terminal
stack-mac persistent timer 0
interface FortyGigabitEthernet1/0/5
channel-group 1 mode desirable
exit
interface FortyGigabitEthernet2/0/5
channel-group 1 mode desirable
exit
interface port-channel 1
shutdown
exit
stackwise-virtual
dual-active detection pagp
dual-active detection pagp trust channel-group 1
exit
interface port-channel 1
no shutdown
end
```

回到 privileged EXEC 模式存檔：

```text
write memory
```

## 驗證

於 Active 交換器 privileged EXEC 模式執行以下檢查：

```text
show switch
show stackwise-virtual
show stackwise-virtual link
show stackwise-virtual neighbors
show stackwise-virtual dual-active-detection
show stackwise-virtual bandwidth
```

預期應看到：
- `show switch`：兩台交換器（`1` 與 `2`）皆在線（`Ready`），Switch 1 為 Active、Switch 2 為 Standby，優先權符合規劃。
- `show stackwise-virtual`：顯示已啟用 SVL 及一致的 Domain ID。
- `show stackwise-virtual link`：列出兩台各自的兩條 SVL 埠，`Link-Status` 皆為 `U`（Up）、`Protocol-Status` 皆為 `R`（Ready）。
- `show stackwise-virtual neighbors`：顯示兩台互為正確的對端 SVL 鄰居與埠號。
- `show stackwise-virtual dual-active-detection`：顯示兩台各自的 DAD 埠 `Status` 皆為 `up`，以及兩台的 `Recovery Reload` 皆為 `Enabled`。
- `show stackwise-virtual bandwidth`：顯示 SVL 總頻寬符合所選鏈路速率與條數。

（**選用切換測試**：若要演練主備切換，可於維護時段在 privileged EXEC 模式執行 `redundancy force-switchover`；**警告：會觸發 Active／Standby 角色切換並使原 Active 重新載入，請確認業務容許短暫切換影響**。）

## 復原

> [!CAUTION]
> **解除 SVL 後，兩台交換器可能會各自帶著相同的管理 IP 位址與組態開機**，造成網路 IP 衝突與迴圈。**在執行 `reload` 之前**，務必先實體隔離第二台交換器的所有業務上行鏈路；且**（維運推論）**解除後原本的 SVL／DAD 埠會變回一般埠，仍可能經由這些連線造成衝突或迴圈，**在下達 `reload` 後、兩台開機完成之前**，也請拔除兩台之間的 SVL 與 DAD 連線，等兩台各自還原設定後再依需要接回。

1. **移除 DAD、SVL 與停用 StackWise Virtual**：若先前曾於 `config-stackwise-virtual` 設定 `dual-active recovery-reload-disable` 或 ePAgP，請在執行 `no stackwise-virtual` 之前先清除對應設定。接著在 Active 交換器的 global configuration 模式依序執行：

```text
configure terminal
interface TwentyFiveGigE1/0/40
no stackwise-virtual dual-active-detection
exit
interface TwentyFiveGigE2/0/40
no stackwise-virtual dual-active-detection
exit
interface HundredGigE1/0/49
no stackwise-virtual link 1
exit
interface HundredGigE1/0/50
no stackwise-virtual link 1
exit
interface HundredGigE2/0/49
no stackwise-virtual link 1
exit
interface HundredGigE2/0/50
no stackwise-virtual link 1
exit
no stackwise-virtual
end
```

2. 回到 privileged EXEC 模式存檔，確認**已實體隔離第二台交換器的業務上行**後執行重新載入，並在**下達 `reload` 後、兩台開機完成之前**拔除兩台之間的 SVL 與 DAD 連線（維運推論：解除後這些埠會變回一般埠，仍可能導致衝突或迴圈；待兩台各自還原設定後再依需要接回）：

```text
write memory
reload
```

3. **還原第二台獨立備份（必做 `renumber`）**：解除後第二台的交換器編號仍停留在 `2`（介面仍為 `2/0/x`），直接還原舊備份（`1/0/x`）會無法對應。請透過 Console 在第二台交換器的 privileged EXEC 模式先改回編號 `1`、存檔並重新載入，確認介面變回 `1/0/x` 後再各自還原備份：

```text
switch 2 renumber 1
write memory
reload
```

## SVL 全斷與 Recovery 模式處理

- 當 **所有 SVL 鏈路同時斷線**（經 DAD 偵測為雙活狀況）：原本的 **Active 交換器**會進入 **recovery 模式**，**自動關閉除 SVL、DAD 與管理介面之外的所有介面**以將自己隔離出網路，Standby 交換器則接手為新的 Active。
- **修復 SVL 之後**：預設行為下，處於 recovery 模式的交換器會在 SVL 恢復後**自動重新載入**並以 **Standby** 身分重新加入（**不需手動重啟**）。
- 若希望修復 SVL 後先留在 recovery 模式以便排查、不要自動重開，可事前在 `stackwise-virtual` 設定模式下加上選用指令 **`dual-active recovery-reload-disable`**。
- **IOS XE 26.2.1 特別提醒**：在 **C9500H（High Performance）**與 C9500X 上，交換器進入 recovery 模式時主機名稱會變回預設的 **`Switch#`**；請不要只靠提示列主機名稱判斷角色，務必執行 **`show stackwise-virtual dual-active-detection`** 確認是否處於 recovery 模式。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| 輸入 `stackwise-virtual` 出現指令不辨識 | 確認兩台授權等級皆為 **Network Advantage**（Network Essentials 不支援） |
| 執行 `show running-config` 看不到 `dual-active-detection` 或 startup-config 看不到 `svl link` | 屬原廠已知行為；請一律改用 `show stackwise-virtual link` 與 `show stackwise-virtual dual-active-detection` 驗證 |
| 首次組成 stack 時某台交換器自動多重新載入一次 | 未事前執行 `switch 1 renumber 2`，兩台編號衝突觸發自動改號重開 |
| 26.2.1 發生異常時交換器提示列變回 `Switch#` | 該交換器可能已進入 Dual-Active recovery 模式，立即執行 `show stackwise-virtual dual-active-detection` 確認並排查 SVL 實體鏈路 |
