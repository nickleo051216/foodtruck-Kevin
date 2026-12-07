# 第 1 步決策紀錄：Supabase Schema + RLS + 登記 RPC

> 2026-11-19（四）Nick 回覆：**D1–D9 全部照建議**
> 交接文件 `claude/foodtruck-trial-handoff.md` 含客戶與報價資訊，因 repo 為公開，暫不納入版控。
> 設計稿（含白話說明）：https://claude.ai/artifact/TAdS1grvjFNWcKS4U5Kb3w

| # | 問題 | 決定 | 實作位置 |
|---|---|---|---|
| D1 | 候補遞補上後要不要車主確認 | 保留名額 30 分鐘，按確認才算；逾時讓給下一位 | `org_settings.offer_minutes`、`accept_offer`、`expire_offers` |
| D2 | 快開場時還要等確認嗎 | 開場前 3 小時內直接遞補 | `org_settings.offer_skip_hours`、`private.fill_open_seats` |
| D3 | 同車主多台車可否登記同一場 | 預設不行，業主可在設定打開 | `org_settings.allow_multi_truck_same_session` |
| D4 | 候補上限 | 等於名額數 | `org_settings.waitlist_limit_ratio = 1` |
| D5 | 何時開放下個月登記 | 每月 15 日 12:00 | `org_settings.open_day / open_time`、`generate_sessions` |
| D6 | 何時截止登記與取消 | 場次前一天 20:00 | `org_settings.close_days_before / close_time` |
| D7 | 3 天內取消扣分 | 試用版只記錄（`is_late_cancel`），不扣分 | `org_settings.apply_credit_penalty = false` |
| D8 | 文件第 4、5 節的「Sheets」 | 全部改用 Supabase，不再寫 Google Sheets | — |
| D9 | 試用環境建在哪 | Nick 帳號下的獨立試用專案（免費方案需定時 ping 防暫停） | — |
| 附加 | 操作紀錄 audit_logs | 試用版就做 | `audit_logs` + `private.write_audit_log` |
| D10 | 20 人同時搶 5 個名額的壓力測試 | **不做**（2026-11-19 Nick）：Kevin 一次推一位業主試用，一個一個來。取代交接文件第 5 節第 1 條與第 8 節第 7 步的壓力測試。登記函式內「鎖住場次再算名額」的那一行保留，當作基本保險 | `supabase/tests/run_tests.sh` 只保留連點測試 |
| D11 | 試用版用哪個 Supabase 專案 | **Kevin'foodtest**（`qavmukksnebhjqxgudnw`，ap-northeast-2，Pro 組織）。2026-11-26 Nick 確定；5 個 migration 已套用、驗證通過、冒煙測試已回滾。之後的 Edge Function、前端、n8n 都接這個專案 | — |
| D12 | 第 2 步：LINE 身分怎麼換成 Supabase 登入 | **方案 A：Edge Function `line-auth` 換證**（2026-11-26 Nick）。前端送 `liff.getIDToken()` → 伺服器向 LINE `POST /oauth2/v2.1/verify` 驗證（client_id = 2010274155）→ 建立 / 找回帳號與 `vendors` → 伺服器端兌換一次性登入連結，回傳 Supabase 登入身分。不採用自簽 JWT（Supabase 已不建議舊的共用密鑰）；Supabase 自訂 OIDC 登入（`custom:line`）留到正式版再實測 | `supabase/functions/line-auth/` |
| D13 | LINE 設定確認 | **已確認**（2026-11-26 Nick 後台截圖）：Provider `Vegenn8n` → LINE Login channel `food-car` 已連結 LINE OA `@266rvwxa`（餐車系統小幫手）＝同一個 Provider，userId 會一致；LIFF `Food-car` Scope 有 `openid, profile`；Endpoint URL `https://foodtruck-kevin.vercel.app/liff`。沒有申請 email 權限，所以帳號用內部代號 email | — |
| D14 | 第 3 步：車主端接真實資料的做法 | **轉接層**（2026-11-26）：`?mode=real&org=市集代號` 登入並加入市集後，把資料庫的場地、時段、場次（`get_sessions`）、自己的車、我的登記（`my_registrations`）轉成 Demo 畫面原本的格式，畫面程式幾乎不用改。登記、候補、取消、確認遞補、讓位改呼叫 RPC，規則與訊息都以資料庫為準。新增餐車一律「待審核」；車主只能改車牌，停用要找業主。原本 `?mode=real` 呼叫 n8n 登記 webhook 的程式已移除 | `liff.html`：`realLoadAll`、`realCall` |
| D15 | 測試市集 | `test-market`（測試市集，`is_demo = true`，試用到 2026-12-31）：測試公園、午場 5 名額、晚場 3 名額、每天開，11–12 月共 122 場；Nick 是 owner，另有一台已審核的「Nick 測試車」。2026-11-26 依 Nick 要求建立，也依 Nick 要求把他加入 `platform_admins` | — |
| D16 | 第 5 步：業主後台怎麼登入、哪些頁改真資料 | **LINE 登入**（2026-11-26 Nick）：新增後台專用 LIFF「Food-car 後台」`2010274155-WuSVZzfK`（Endpoint `/admin`，同一個 `food-car` channel，所以 `line-auth` 不用改）。登入後只有該市集 `org_admins` 名單上的人（或平台管理員）進得來，其他人看到「沒有後台權限」。`?mode=real&org=市集代號` 時，即時總覽（今日排班、KPI）、排班月曆、待審核（新車核准／退回）、場地管理（暫停／開放）改讀真實資料；其他頁面仍是 Demo。Demo 的帳號密碼登入在真實模式停用 | `admin.html` 第二段 `<script>` |
| D17 | 第 6 步：推播怎麼送 | **資料庫記錄、n8n 發送**（2026-12-01 Nick 確認設計）：資料庫把通知寫進 `notification_outbox`（每則都帶市集代號），n8n 每 1 分鐘用 `n8n_worker` 領取（`claim_notifications`）→ 依種類組成 LINE 按鈕訊息 → 呼叫 Messaging API push（帶 `X-Line-Retry-Key` 防重複）→ 回報（`mark_notification`），失敗最多重試 5 次。新增「前一天提醒」：pg_cron 每天台灣時間 18:00 執行 `enqueue_reminders()`，同一筆登記只提醒一次。推播用 HTTP Request 節點直接呼叫 LINE API（不依賴社群節點的參數格式）。`n8n_worker` 密碼與 n8n 連線由 Nick 自己設定 | `migrations/20261201000600_reminders.sql`、`n8n/` |
| D18 | 第 4 步：拍照報到 | **前端壓縮後上傳、資料庫把關**（2026-12-02）：真實模式拍照後在手機上壓成 JPEG（長邊 1280px、約 150～400KB），上傳到私密空間 `checkin-photos/市集/車主/日期/`，再呼叫 `check_in` 拿序號（例 `1202-AM-出01`）。時間窗、照片必須是本人上傳、重複按不重複給號都由資料庫判斷；補上「收攤照必須在出攤報到之後」（migration 0700）。真實模式拿掉「範例照片」按鈕。看照片時才產生 10 分鐘有效的臨時連結。登記要等收攤時間窗過了（結束後 90 分鐘）才移到「歷史」。90 天自動刪照片留到 2027-03 前再做（試用期內不會有到期照片） | `liff.html`、`migrations/20261202000700_checkin_order.sql` |
| D19 | 後台拍照稽核改讀真實照片 | （2026-12-02）`?mode=real` 時讀近 14 天已確認場次與報到紀錄：時間窗過了才算「未報到」（開場後 60 分）或「缺收攤照」（結束後 60 分），避免場次還沒開始就被誤判。縮圖用 10 分鐘臨時連結，點開看大圖。抽查按「看起來 OK／有問題（要填原因）」寫回 `checkins.audit_status / audit_note`，審核人與時間由資料庫自動記錄；車主不能改自己的稽核結果、業主也不能改序號。KPI 文字改為「試用期僅記錄，不扣信用分」（D7）。「提醒補傳」推播留待之後 | `admin.html` |
| D20 | 真實模式藏起還沒接真資料的畫面 | （2026-12-07）`?mode=real` 時由 `aHideDemoBlocks()` 一進來就藏：側欄只留 即時總覽／排班月曆／待審核／場地管理／拍照稽核（空的分組標題一起藏）；上方只留「登出」；總覽藏「信用觀察名單」KPI 與右側「異常警示／場地容量熱度」，今日排班改整排；待審核只留「新增餐車申請」並藏「查看申請人」按鈕。只藏畫面不刪程式，之後接上真資料拿掉對應一行即可。Demo 模式前後截圖逐像素相同。復原：revert 這次 commit（無資料庫變更） | `admin.html` |

## 本機驗證結果（2026-11-19）

`bash supabase/tests/run_tests.sh`：功能測試 73 項全部通過；同一台車連點 10 次只寫入 1 筆；rollback 後可完整重新套用。

## 尚未處理（留給後續步驟）

- 第 2 步：`line-auth` 已寫好並通過本機測試（D12）；2026-11-26 已部署到 Kevin'foodtest（2b，v1，verify_jwt=false），外部測試擋得住其他網站、假 token、缺 token；；2c 完成：`liff.html` 在 `?mode=real` 時用 ID Token 換 Supabase 登入，左下角顯示連線檢查（LIFF / openid / OA 連結 / Supabase 登入 / 加入市集）；待 Nick 手機實測（2d）
- 第 4 步：照片 90 天清除（需透過 Storage API 刪檔，最早 2027-03 才會有到期照片）
- 第 6 步：n8n 用 `n8n_worker` 帳號呼叫 `claim_notifications` / `mark_notification` 發 LINE OA 推播；每日 ping 防止免費專案暫停
- 預留表：`credit_events`、`payments`、`private_events`、`truck_change_requests`
