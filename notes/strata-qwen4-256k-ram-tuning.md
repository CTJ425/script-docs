---
title: 在 Intel Arc B580 + 64GB RAM 上調校 Strata（Qwen4-35B-A3B）256K Context 與記憶體配置
date: 2026-12-24
updated: 2026-12-24
description: 記錄在 Intel Arc B580（12GB VRAM）與 64GB Host RAM 上，將 Strata + Qwen4-35B-A3B 從 128K 升級至 256K、評估 400K 風險、最大化利用主機記憶體，以及搭配 pi agent 調整 contextWindow 與無痛重啟續跑的實戰經驗。
tags: [strata, llm, qwen4, intel-arc, pi]
---

在單張 12GB VRAM 顯示卡（Intel Arc B580）搭配 64GB Host RAM 的 Linux 桌機上，透過 **Strata**（SYCL backend）執行 **Qwen4-35B-A3B Balanced** 作為本地 Coding Agent（`pi`）後端時，最常遇到的瓶頸是長對話過早觸發 Auto-compacting，以及多組對話快取被頻繁驅逐導致冷重讀耗時過長。

這篇筆記整理實際查證引擎參數、硬體限制與壓測推算後的設定決策，包含：

- 為什麼後端開了 128K，客戶端卻在 78K 就提早壓縮
- 128K / 256K / 400K / 512K 在 12GB VRAM 上的取捨與風險
- 如何在 64GB Host RAM 上最大化利用記憶體，同時為桌面與瀏覽器保留安全餘裕
- 升級 Strata 與重啟 `pi` 並接續既有工作階段的完整操作流程

---

## 硬體與軟體基準環境

| 項目 | 規格 / 版本 |
| :--- | :--- |
| **GPU** | Intel Arc B580（12GB VRAM，SYCL / Level Zero VMM） |
| **Host RAM** | 64GB（Linux 可用約 62.4 GiB） |
| **推論引擎** | Strata `0.1.84-linux-x86_64-sycl` |
| **模型** | `Qwen4-35B-A3B` Balanced-v3（`.strata` 專家檔約 23.16 GiB + `PLE-Q8_0.gguf` 約 20.26 GiB） |
| **模型架構特性** | 原生 `context_length = 1,048,576`（1M，免 YaRN）；30 層 GDN（固定 state ~63 MiB）+ 10 層 Full/QSA Attention（`2 KV heads × dim 256`，sparse indexer `top_k = 2048`） |
| **Agent 客戶端** | `pi`（OpenAI-compatible API 連線 `http://127.0.0.1:8080/v1`） |

---

## 一、先釐清瓶頸：為什麼 78K 就觸發 Auto-compacting？

最初觀察 `pi` 狀態列時，發現上下文跑到約 `79.7% / 98k` 就觸發自動壓縮（`Auto-compacting...`），而且本地 35B 模型整理一次長上下文會卡住約 1 分鐘。

檢查後發現瓶頸不在 Strata，而在 `pi` 自身的設定檔：

- **Strata 端**：啟動參數早已開啟 `--max-context 131072`（128K）。
- **`pi` 端（`~/.pi/agent/models.json` 與 `settings.json`）**：
  - `contextWindow` 設為 `98304`（96K）
  - `compaction.reserveTokens` 設為 `20000`
  - 實際觸發壓縮門檻為 `98,304 - 20,000 = 78,304` tokens

> [!TIP]
> 調整長上下文時，**後端引擎的 `--max-context` 與客戶端的 `contextWindow` 必須同步對齊**。在 `pi` 中，`reserveTokens`（預設 20,000）會從 `contextWindow` 扣除作為安全空間；若 `maxTokens` 為 `16384`，將 `contextWindow` 設為與 Strata 相同的 `262144` 時，壓縮會在約 `242K` 觸發，保留的 20K 空間剛好容納單次輸出而不會撞到引擎上限。

---

## 二、Context 要開多大？256K vs 400K vs 512K 實測評估

Qwen4-35B-A3B 因為只有 10 層完整注意力、其餘 30 層為固定狀態大小的 GDN，KV cache 成長遠比傳統 Dense/MoE Transformer 省記憶體。

在 Strata 的 `qwen4_fit.py` 與實機 engine log 中，各 KV 格式每 token 的開銷（含 sparse indexer 約 `1,280 B/tok`）如下：

- `--kv int8`：`10,560 B/tok`（KV）+ `1,280 B/tok`（indexer）
- `--kv k8v4`（INT8 K + Q4_0 V）：`8,160 B/tok` + `1,280 B/tok`（省約 20% KV VRAM，注意力分數仍維持 INT8 精度）
- `--kv q4_0`：`5,760 B/tok` + `1,280 B/tok`

### 12GB VRAM 彈性池（`--kv-grow`）試算

Arc B580 載入 dense 權重與緩衝區後，VRAM 內可配置約 **3,004–3,303 個專家 slots（6.19–6.81 GiB）**。開啟 `--kv-grow` 後，Strata 啟動時只預配 16K cells（`0.20 GiB`），對話變長時才動態向冷門專家 slots 借空間：

| Context | `--kv int8` KV 空間（不含 indexer） | 滿載剩餘 VRAM 專家 slots（基準 ~3,303） | 單一對話快照（RAM） | 全量冷讀估時（~1,050 tok/s） | 綜合評估 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **128K** | ~1.29 GiB（實測） | ~2,700+ | ~2.0 GiB | ~2 分鐘 | 非常寬裕，decode ~53–58 tok/s |
| **256K** | ~2.58 GiB（實測上限） | ~2,050（~62%） | ~3.7–4.0 GiB | ~4 分鐘 | **推薦甜蜜點**，兼顧速度與長任務 |
| **400K** | ~4.0 GiB（`k8v4` 約 3.1 GiB） | ~1,270–1,430（~40%） | ~5.8–6.3 GiB | ~6.5 分鐘 | 風險偏高，不建議直接跳級 |
| **512K** | ~5.2 GiB（含 indexer 逼近彈性池上限） | 極少 | ~7.5+ GiB | ~8+ 分鐘 | 需降 `k8v4`/`q4_0` 或開 `--kv-resident` 串流主記憶體（會明顯掉速） |

### 為什麼不建議直接拉到 400K？

1. **冷讀懲罰過長**：一旦重啟引擎、快取被驅逐，或 `pi` 壓縮重寫前綴導致 cache miss，400K 全量重讀要等約 **6.5 分鐘**。
2. **長對話時 decode 掉速**：滿載 400K（`int8`）時 VRAM 只剩約四成專家 slots，大量專家運算會落回 CPU（AVX2），推論速度會顯著下滑。
3. **RAM 快照擠壓**：單份 400K 對話快照達 ~6 GiB，在 64GB Host RAM 下同時容納的對話數大減；若硬調高快取上限，反而會擠掉專家檔的 OS page cache。
4. **有效檢索品質**：原生支援 1M 不代表量化後的 35B-A3B（僅 3B active）在 300K–400K 仍能穩定檢索細節。

**結論**：先以 **256K + `--kv int8` + `--kv-grow`** 作為主力；因為有 `--kv-grow`，平時短於 128K 的對話**完全沒有額外 VRAM 或速度損耗**。若未來實測 240K 下 decode 仍 ≥ 40 tok/s 且長文檢索品質滿意，再考慮往 400K + `--kv k8v4` 推進。

---

## 三、64GB Host RAM 最大化配置策略

主機實體記憶體為 64GB（Linux `MemTotal` 約 **62.4 GiB**），目標是盡可能讓 Strata 吃滿可用 RAM 來減少冷讀與 SSD 存取，同時保留 **2–4 GiB** 給桌面環境與瀏覽器使用。

### 關鍵觀念：不要盲目把 PLE 全鎖進 RAM（`--ple-io ram`）

`Qwen4-35B-A3B` 的兩個大檔分別是：

- **專家檔（`Balanced.strata`）**：約 **23.16 GiB**，透過 OS page cache 常駐記憶體。**這份檔案絕對不能被擠出 page cache**，否則專家 miss 落回 SSD 會讓推論暴跌超過 60%。
- **PLE n-gram 表（`PLE-Q8_0.gguf`）**：約 **20.26 GiB**（1.6 億筆 rows）。

在 62.4 GiB RAM 下，如果用 `--ple-io ram` 把 20.3 GiB 鎖死（`mlock`），加上 23.2 GiB 專家檔、3 GiB 引擎本身與 4 GiB 系統/瀏覽器，留給對話快取的空間只剩 ~9 GiB（256K 僅夠放 2 份快照），會頻繁觸發 conversation cache eviction；而 NVMe SSD 實測 `--ple-io direct` 讀取速度已達 **59,000–72,000 rows/s**，在 B580 上多數延遲會被運算隱藏。

因此更佳的配置是：**維持 `--ple-io direct` 保護 page cache，同時把省下來的 RAM 精準分配給「熱點 PLE row cache」與「大型 conversation cache」**：

| 記憶體用途 | 參數 / 來源 | 估計佔用 | 說明 |
| :--- | :--- | :---: | :--- |
| 專家檔常駐 | OS page cache（`Balanced.strata`） | ~23.2 GiB | 100% 留在記憶體，避免回落 SSD |
| PLE 熱點 n-gram 快取 | `--ple-row-cache 33554432` | ~2.8 GiB | 預設僅 1M rows（~90 MiB），放大 32 倍至 32M rows（每筆 90 B），依 Zipf 分佈涵蓋絕大多數重複查詢 |
| 對話狀態快取 | `--conversation-cache-mib 26624`、`--conversation-cache-slots 8` | 最高 26.0 GiB | 從預設自動值 15.5 GiB 提升至 26 GiB，可停駐約 6–7 份滿載 256K 對話 |
| Strata 引擎與緩衝 | repacked dense / head / runtime | ~3.0 GiB | 固定開銷 |
| 系統、桌面與 Agent | GNOME / 瀏覽器 / CLI | ~4.0 GiB | 日常基準 |
| **強制保留餘裕** | `--conversation-cache-min-free-mib 3072` | **≥ 3.0 GiB** | 停駐或還原快照時的實體記憶體硬下限，確保瀏覽網頁不卡頓、不觸發 OOM |

滿載合計約 **~59 / 62.4 GiB**，把 64GB RAM 幾乎完全榨乾在最有感的快取上，又守住 3 GiB 的桌面安全底線。

---

## 四、實際套用與重啟步驟

### 1. 調整 `pi` 的 `contextWindow`

先備份再修改 `~/.pi/agent/models.json`，將對應模型的 `contextWindow` 改為 `262144`：

```bash
cp ~/.pi/agent/models.json ~/.pi/agent/models.json.bak
```

```json
{
  "id": "qwen4-35b-a3b-custom-qwen4-abliterated",
  "name": "Qwen4-35B-A3B Balanced-v3 (Strata)",
  "reasoning": true,
  "input": ["text"],
  "contextWindow": 262144,
  "maxTokens": 16384
}
```

### 2. 安全停止既有 `pi` 與舊版 Strata

若背景已有執行中的 `pi`（例如透過 `hc` 管理的終端），先中斷並乾淨退出，避免引擎重啟瞬間在 session 寫入連線錯誤：

```bash
strata runtime stop --profile launch-balanced-128k
```

### 3. 以 256K 與 64GB RAM 調校參數啟動 Strata

先用 `--plan` 預檢參數無誤，再去掉 `--plan` 正式啟動：

```bash
strata launch --no-tui --yes \
  --family qwen4-35b-a3b \
  --model Balanced \
  --model-path ~/models/qwen4-35b-a3b-abliterated/Qwen4-35B-A3B-Balanced-v3-abliterated.strata \
  --custom-label qwen4-abliterated \
  --context 262144 \
  --kv int8 \
  --access local \
  --port 8080 \
  --api-key "$STRATA_API_KEY" \
  --tune skip \
  --mtp off \
  --vision off \
  --set ple-io=direct \
  --set ple-row-cache=33554432 \
  --set conversation-cache-slots=8 \
  --set conversation-cache-mib=26624 \
  --set conversation-cache-min-free-mib=3072
```

> [!NOTE]
> 若僅在本機使用，建議維持 `--access local`（僅綁定 `127.0.0.1:8080`）；若有跨裝置需求再改為 `--access tailscale`。加上 `--save-preset <NAME>` 可將這組設定存成預設集方便日後重跑。

### 4. 重新開啟 `pi` 並接續原本的 Session

在原本的工作目錄下執行 `pi -c`（自動接續該目錄最新的 session）或指定 session ID：

```bash
pi -c
# 或指定特定 session
pi --session <SESSION_ID>
```

---

## 五、驗證要點

1. **檢查 Strata 啟動 log**（`~/.local/state/strata/launch/balanced-256k.engine.log`）：
   - 確認出現 `elastic K/V: 16384 of 262144 cells in VRAM (0.20 of 2.58 GiB)`
   - 確認 `expert cache` 正常載入（B580 約 `3,004 slots / 6.19 GiB`）且剩餘 VRAM > 500 MiB
   - 確認指令列帶入 `--ple-row-cache 33554432`、`--conversation-cache-mib 26624` 與 `--conversation-cache-min-free-mib 3072`
2. **檢查服務狀態與硬體資源**：

```bash
strata status
free -h
```

3. **確認 `pi` 狀態列**：
   - 底部上下文分母由 `/98k` 變為 **`/262k`**，且新送出的請求在 `strata status` 中顯示 `In flight 1` 並正常完成推論。
