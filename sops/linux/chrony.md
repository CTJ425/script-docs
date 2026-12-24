---
title: 設定 chrony 時間同步
description: 在 RHEL 9 家族主機上設定 chrony 用戶端指向內部 NTP 伺服器，並驗證校時狀態。
status: draft
appliesTo: [RHEL 9, Rocky Linux 9, AlmaLinux 9, chrony 4.x]
updated: 2026-12-24
source:
  - title: RHEL 9 Configuring time synchronization (chrony)
    url: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/configuring_basic_system_settings/configuring-time-synchronization_configuring-basic-system-settings
tags: [linux, rhel, ntp, chrony]
---

TLS 憑證驗證、叢集心跳與日誌排查都仰賴準確的系統時間。RHEL 9 預設以 `chronyd` 取代舊版 `ntpd` 與 `ntpdate`，這份 SOP 將主機指向內部 NTP 伺服器並完成驗證。

## 適用範圍

- **適用**：RHEL 9 家族主機，需向既有內部 NTP 伺服器同步時間。
- **不適用**：要把主機當成內部 NTP 伺服器提供對外授時（需另開 `allow` 網段與防火牆 `ntp` 服務），或已由其他校時服務接管時間的環境。
- **變更內容**：修改 `/etc/chrony.conf`，啟用並重啟 `chronyd.service`。
- **所需權限**：`root` 或具 `sudo` 權限的帳號。
- **服務影響**：一般情況下 `chronyd` 以微調（slew）方式慢慢拉齊時間，不影響服務；若時間偏差過大而執行立即跳時（`makestep`），對時間單調遞增敏感的資料庫或分散式服務可能受影響。

## 事前準備

1. 確認主機到內部 NTP 伺服器的 **UDP 123** 可互通。
2. 設定變數，把範例位址換成實際的內部 NTP 伺服器：

```bash
export NTP_SERVER="192.0.2.10"
```

3. 確認沒有其他時間同步服務同時運作（例如 `ntpd` 或 `systemd-timesyncd`）：

```bash
systemctl status ntpd systemd-timesyncd --no-pager 2>/dev/null || true
```

## 執行步驟

### 1. 安裝 chrony（若尚未安裝）並備份設定檔

```bash
dnf install -y chrony
cp -a /etc/chrony.conf /etc/chrony.conf.bak
```

### 2. 設定內部 NTP 伺服器與校時參數

> [!NOTE]
> `iburst` 讓 `chronyd` 啟動初期快速送出數次查詢以縮短收斂時間；RHEL 9 預設設定檔已包含 `makestep 1.0 3`（前三次偏移超過 1 秒允許直接跳時，之後改漸進微調）與 `rtcsync`（由核心定期寫回 RTC，不需手動執行 `hwclock -w`）。若預設檔保留了 `sourcedir /run/chrony-dhcp`，主機仍會接受 DHCP 派發的 NTP 伺服器，不希望採用時可一併註解該行。

保留 RHEL 9 預設設定檔中的 `keyfile`、`ntsdumpdir`、`leapsectz` 等項目，只註解既有 `pool` 與 `server` 行，再加入內部 NTP 伺服器：

```bash
sed -i -E 's/^((pool|server)[[:space:]])/# \1/' /etc/chrony.conf
echo "server ${NTP_SERVER} iburst" >> /etc/chrony.conf
```

若有兩台以上內部 NTP 伺服器，可再追加多行 `server <IP> iburst` 以提高可用性。

### 3. 啟用並重啟 chronyd

```bash
systemctl enable --now chronyd
systemctl restart chronyd
```

### 4. 時間偏移過大時手動立即校正（選用）

> [!WARNING]
> `chronyc makestep` 會讓系統時間瞬間往前或往後跳動。若主機上正在執行資料庫、叢集或對時間回撥敏感的程式，請先停用服務或改等 `chronyd` 慢慢微調。

```bash
chronyc makestep
```

執行成功時應回傳 `200 OK`。

## 驗證

查看時間來源狀態：

```bash
chronyc sources -v
```

預期結果：目標 NTP 伺服器左側狀態應為 `^*`（表示目前正與該來源同步），`Reach` 欄位會隨查詢次數逐步上升至 `377`（八進位，代表最近 8 次查詢皆成功）。

查看同步追蹤摘要：

```bash
chronyc tracking
```

預期結果：`Reference ID` 應顯示目標 NTP 伺服器，`Stratum` 為有效層級（通常 2–4），`System time` 偏移應在毫秒或微秒等級，且 `Leap status` 應為 `Normal`。

## 復原

還原備份設定檔並重啟 `chronyd`：

```bash
cp -a /etc/chrony.conf.bak /etc/chrony.conf
systemctl restart chronyd
chronyc sources -v
```

確認時間來源已切回原本設定後，即可刪除 `/etc/chrony.conf.bak`。

## 疑難排解

| 症狀 | 排查方向 |
| --- | --- |
| `sources` 顯示 `^?` 且 `Reach` 為 `0` | 確認主機到 NTP 伺服器的 UDP 123 沒有被防火牆擋掉，並確認 NTP 伺服器端已允許本機網段查詢 |
| `Leap status` 顯示 `Not synchronised` | 等待 1–2 分鐘再查；若仍無法同步，檢查 `journalctl -u chronyd` 是否有拒絕或逾時訊息 |
| 重開機後時間大幅跑掉 | 確認 `/etc/chrony.conf` 已啟用 `rtcsync`，並檢查虛擬機是否同時開啟 Hypervisor 宿主機時間同步而互相拉扯 |
