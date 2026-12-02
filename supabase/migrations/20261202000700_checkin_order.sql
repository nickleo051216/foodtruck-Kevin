-- =====================================================================
-- 餐車市集排班系統｜試用版資料庫 第 7 部分：拍照報到補強（第 4 步）
-- 2026-12-02
--
-- 白話說明：
--   收攤照必須在出攤報到之後才能拍。原本只有車主端畫面會擋，
--   直接呼叫 API 的話可以跳過出攤照，現在由資料庫把關。
--   其餘規則（報到時間窗、照片必須是本人上傳、重複按不重複給號）不變。
-- =====================================================================

create or replace function public.check_in(p_registration_id uuid, p_kind text, p_storage_path text)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_uid    uuid := (select auth.uid());
  v_r      public.registrations%rowtype;
  v_s      public.sessions%rowtype;
  v_cfg    public.org_settings%rowtype;
  v_slot   public.venue_slots%rowtype;
  v_from   timestamptz;
  v_to     timestamptz;
  v_exist  public.checkins%rowtype;
  v_seq    integer;
  v_code   text;
  v_photo  uuid;
begin
  if v_uid is null then
    return private.result(false, 'not_authenticated', '請先透過 LINE 登入');
  end if;
  if p_kind not in ('in','out') then
    return private.result(false, 'bad_kind', '報到類型錯誤');
  end if;
  select * into v_r from public.registrations where id = p_registration_id and vendor_id = v_uid;
  if not found then
    return private.result(false, 'registration_not_found', '找不到這筆登記');
  end if;
  if v_r.status <> 'confirmed' then
    return private.result(false, 'not_confirmed', '只有已確認的登記可以報到');
  end if;

  select * into v_s   from public.sessions where id = v_r.session_id for update;
  select * into v_cfg from public.org_settings where org_id = v_r.org_id;
  select * into v_slot from public.venue_slots where id = v_s.slot_id;

  if v_s.status = 'cancelled' then
    return private.result(false, 'session_cancelled', '此場次已取消');
  end if;

  -- 已經報到過 → 回傳原本的序號（重複按不會拿到新號碼）
  select * into v_exist from public.checkins where registration_id = v_r.id and kind = p_kind;
  if found then
    return private.result(true, 'already_checked_in', '已經報到過了',
      jsonb_build_object('seq_no', v_exist.seq_no, 'display_code', v_exist.display_code));
  end if;

  -- 收攤照一定要在出攤報到之後（2026-12-02 補上：原本只有畫面擋，資料庫沒擋）
  if p_kind = 'out' and not exists (select 1 from public.checkins where registration_id = v_r.id and kind = 'in') then
    return private.result(false, 'not_checked_in', '請先完成出攤報到，再拍收攤照');
  end if;

  if p_kind = 'in' then
    v_from := v_s.starts_at - make_interval(mins => v_cfg.checkin_in_before_min);
    v_to   := v_s.starts_at + make_interval(mins => v_cfg.checkin_in_after_min);
  else
    v_from := v_s.ends_at - make_interval(mins => v_cfg.checkin_out_before_min);
    v_to   := v_s.ends_at + make_interval(mins => v_cfg.checkin_out_after_min);
  end if;
  if now() < v_from or now() > v_to then
    return private.result(false, 'outside_window',
      case when p_kind = 'in' then '出攤' else '收攤' end || '照請在 ' ||
      private.fmt_tw(v_from) || '～' || to_char(v_to at time zone 'Asia/Taipei', 'HH24:MI') || ' 之間拍攝');
  end if;

  -- 照片必須是本人上傳到自己資料夾的檔案
  if p_storage_path is null
     or p_storage_path not like (v_r.org_id::text || '/' || v_uid::text || '/%') then
    return private.result(false, 'bad_photo_path', '照片位置不正確，請重新拍照');
  end if;
  perform 1 from storage.objects
   where bucket_id = 'checkin-photos' and name = p_storage_path and owner = v_uid;
  if not found then
    return private.result(false, 'photo_not_uploaded', '照片還沒上傳完成，請稍候再試');
  end if;

  select coalesce(max(seq_no), 0) + 1 into v_seq
    from public.checkins where session_id = v_s.id and kind = p_kind;
  v_code := to_char(v_s.date, 'MMDD') || '-' || v_slot.code || '-' ||
            case when p_kind = 'in' then '出' else '收' end || lpad(v_seq::text, 2, '0');

  insert into public.photos(org_id, vendor_id, storage_path, uploaded_by, expires_at)
  values (v_r.org_id, v_uid, p_storage_path, v_uid, now() + make_interval(days => v_cfg.photo_retention_days))
  on conflict (storage_path) do update set storage_path = excluded.storage_path
  returning id into v_photo;

  insert into public.checkins(org_id, registration_id, session_id, vendor_id, kind, seq_no, display_code, photo_id)
  values (v_r.org_id, v_r.id, v_s.id, v_uid, p_kind, v_seq, v_code, v_photo);

  return private.result(true, 'checked_in',
    case when p_kind = 'in' then '出攤報到完成' else '收攤報到完成' end || '，序號 ' || v_code,
    jsonb_build_object('seq_no', v_seq, 'display_code', v_code));
end;
$$;

revoke all on function public.check_in(uuid, text, text) from public, anon;
grant execute on function public.check_in(uuid, text, text) to authenticated;
