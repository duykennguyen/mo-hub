-- =====================================================================
-- XUẤT ICAL THEO CĂN (Mô House Calendar · mốc M6)
--
-- Airbnb và các sàn khác đọc link .ics riêng của từng căn (Edge Function `ical`)
-- rồi tự chặn những ngày Mô đã có khách — khỏi chặn tay sau mỗi booking mới.
--
-- Mỗi căn có một token bí mật 64 ký tự hex (≈ 244 bit ngẫu nhiên từ gen_random_uuid).
-- Ai có link chỉ thấy NGÀY BẬN của đúng căn đó: không tên khách, SĐT, tiền,
-- kênh hay ghi chú.
--
-- Quyền:
--   · ical_tokens            : chỉ admin đọc (RLS). Không ai ghi thẳng — tạo/đổi qua hàm.
--   · tao_lai_token_ical(căn) : chỉ admin. Đổi token thì link cũ chết ngay.
--   · ical_lich_ban(token)    : chỉ máy chủ (Edge Function gọi bằng service role).
--                               Hàm tự giới hạn: chỉ trả ngày bận của căn khớp token.
-- =====================================================================

create table public.ical_tokens (
  unit_id    uuid primary key references public.units(id) on delete cascade,
  token      text not null unique check (token ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  created_by text
);
alter table public.ical_tokens enable row level security;
create policy "ical_tokens: admin xem" on public.ical_tokens for select using (is_admin());
-- Khách (khóa publishable) không chạm được bảng; người đăng nhập chỉ được đọc, RLS lọc còn admin.
revoke all on public.ical_tokens from anon, authenticated;
grant select on public.ical_tokens to authenticated;

-- ---------- Admin tạo / đổi link của một căn ----------
create or replace function public.tao_lai_token_ical(p_unit uuid) returns text
language plpgsql volatile security definer set search_path = public as $$
declare
  v_token text := encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex');
begin
  if not (la_may_chu() or is_admin()) then
    raise exception 'Chỉ quản trị viên mới tạo hoặc đổi link lịch iCal' using errcode = '42501';
  end if;
  if not exists (select 1 from units where id = p_unit) then
    raise exception 'Không tìm thấy căn này';
  end if;
  insert into ical_tokens (unit_id, token, created_by) values (p_unit, v_token, actor_label())
  on conflict (unit_id) do update
    set token = excluded.token, created_at = now(), created_by = excluded.created_by;
  return v_token;
end $$;

-- ---------- Edge Function đọc ngày bận theo token ----------
-- Trả null nếu token không khớp căn nào (function trả 404).
-- Chỉ booking còn chiếm chỗ (giữ chỗ / đã cọc / đang ở), chưa xóa, chưa trả phòng xong
-- trước hôm nay — sàn không cần lịch cũ. Ngày theo quy ước [tu, den): den = ngày trả phòng.
-- uid băm từ token + số booking: ổn định để sàn cập nhật đúng sự kiện, không lộ số booking.
create or replace function public.ical_lich_ban(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t       public.ical_tokens%rowtype;
  v_homnay date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  if not la_may_chu() then
    raise exception 'Hàm này chỉ chạy trên máy chủ' using errcode = '42501';
  end if;
  select * into t from ical_tokens where token = p_token;
  if not found then return null; end if;

  return jsonb_build_object('su_kien', coalesce((
    select jsonb_agg(jsonb_build_object(
             'uid', left(encode(sha256(convert_to(t.token || ':' || b.id, 'UTF8')), 'hex'), 32),
             'tu', b.start_date, 'den', b.end_date, 'trang_thai', b.status)
           order by b.start_date)
      from bookings b
     where b.unit_id = t.unit_id
       and b.deleted_at is null
       and b.status in ('giu_cho', 'da_coc', 'dang_o')
       and b.end_date >= v_homnay
  ), '[]'::jsonb));
end $$;

revoke all on function public.tao_lai_token_ical(uuid) from public, anon;
grant execute on function public.tao_lai_token_ical(uuid) to authenticated, service_role;
revoke all on function public.ical_lich_ban(text) from public, anon, authenticated;
grant execute on function public.ical_lich_ban(text) to service_role;

-- Tạo sẵn link cho mọi căn đang khai thác (giá trị token chỉ nằm trong database).
insert into public.ical_tokens (unit_id, token, created_by)
select id, encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex'), 'Hệ thống'
  from public.units where active
on conflict do nothing;
