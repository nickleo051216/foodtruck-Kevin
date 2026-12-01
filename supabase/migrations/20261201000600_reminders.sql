-- =====================================================================
-- 餐車市集排班系統｜試用版資料庫 第 6 部分：推播（第 6 步）
-- 2026-12-01
--
-- 白話說明：
--   1. 每則待發推播都多帶「市集代號、市集名稱」，n8n 才能組出直接開到該市集的按鈕連結
--   2. 新增「前一天提醒」：每天台灣時間 18:00，幫「明天有已確認場次」的車主各放一則提醒
--      同一筆登記只會提醒一次（重複執行也不會重複發）
--   實際發送由 n8n 負責（用 n8n_worker 帳號呼叫 claim_notifications / mark_notification）
-- =====================================================================

-- 1. 待發推播多帶市集資訊（函式名稱與參數不變，只是內容多兩個欄位）
create or replace function private.enqueue_notification(p_org_id uuid, p_vendor_id uuid, p_kind text, p_payload jsonb)
returns void
language sql security definer
set search_path = ''
as $$
  insert into public.notification_outbox(org_id, vendor_id, line_user_id, kind, payload)
  select p_org_id, v.id, v.line_user_id, p_kind,
         p_payload || jsonb_build_object('is_oa_friend', v.is_oa_friend, 'display_name', v.display_name,
                                         'org_slug', o.slug, 'org_name', o.name)
  from public.vendors v
  join public.orgs o on o.id = p_org_id
  where v.id = p_vendor_id;
$$;
revoke all on function private.enqueue_notification(uuid, uuid, text, jsonb) from public, anon, authenticated;

-- 防止同一筆登記重複提醒（只針對 reminder）
create unique index if not exists notification_outbox_one_reminder
  on public.notification_outbox ((payload->>'registration_id'))
  where kind = 'reminder';

-- 2. 前一天提醒
create or replace function public.enqueue_reminders()
returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  v_r      record;
  v_count  integer := 0;
  v_tomorrow date := (now() at time zone 'Asia/Taipei')::date + 1;
begin
  for v_r in
    select r.id as registration_id, r.org_id, r.vendor_id, r.session_id, t.name as truck_name
      from public.registrations r
      join public.sessions s on s.id = r.session_id
      join public.trucks t on t.id = r.truck_id
      join public.orgs o on o.id = r.org_id
     where r.status = 'confirmed'
       and s.status = 'open'
       and o.status in ('trial', 'active')
       and (s.starts_at at time zone 'Asia/Taipei')::date = v_tomorrow
       and not exists (select 1 from public.notification_outbox n
                        where n.kind = 'reminder' and n.payload->>'registration_id' = r.id::text)
  loop
    perform private.enqueue_notification(v_r.org_id, v_r.vendor_id, 'reminder',
      private.session_payload(v_r.session_id) || jsonb_build_object(
        'registration_id', v_r.registration_id, 'truck_name', v_r.truck_name));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- 只給排程（postgres）執行，不開放給任何網頁使用者
revoke all on function public.enqueue_reminders() from public, anon, authenticated;

-- 每天台灣時間 18:00（= UTC 10:00）
select cron.schedule('foodtruck-daily-reminders', '0 10 * * *', $$select public.enqueue_reminders()$$);
