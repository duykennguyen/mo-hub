-- =====================================================================
-- Booking giữ trên lịch Mô nhưng KHÔNG chặn Airbnb (13/12/2026)
-- Chủ dự án: "booking tôi đang tạm giữ … không có khóa trên Airbnb".
-- Giữ chỗ tạm cho môi giới vẫn nằm trên lịch Mô (vẫn chống trùng trên Mô),
-- nhưng link iCal không gửi những ngày đó sang Airbnb, Airbnb vẫn bán được.
-- Mặc định = chặn (như trước), chỉ tắt từng booking khi cần.
-- =====================================================================

alter table public.bookings
  add column chan_ota boolean not null default true;

comment on column public.bookings.chan_ota is
  'true (mặc định) = link iCal gửi ngày bận của booking này sang Airbnb/OTA. false = chỉ giữ trên lịch Mô, OTA vẫn mở bán (giữ chỗ tạm). Không ảnh hưởng chống trùng lịch trên Mô.';

-- Link iCal: như migration 20261213000001, thêm điều kiện b.chan_ota.
-- Áp cho cả ngày bận của căn chứa / phòng bên trong (booking không chặn OTA thì
-- cũng không khóa chéo trên OTA).
create or replace function public.ical_lich_ban(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t        public.ical_tokens%rowtype;
  v_cha    uuid;
  v_homnay date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  if not la_may_chu() then
    raise exception 'Hàm này chỉ chạy trên máy chủ' using errcode = '42501';
  end if;
  select * into t from ical_tokens where token = p_token;
  if not found then return null; end if;
  select parent_unit_id into v_cha from units where id = t.unit_id;

  return jsonb_build_object('su_kien', coalesce((
    select jsonb_agg(jsonb_build_object(
             'uid', left(encode(sha256(convert_to(t.token || ':' || b.id, 'UTF8')), 'hex'), 32),
             'tu', b.start_date, 'den', b.end_date, 'trang_thai', b.status)
           order by b.start_date, b.id)
      from bookings b
      join units ub on ub.id = b.unit_id
     where (b.unit_id = t.unit_id or ub.id = v_cha or ub.parent_unit_id = t.unit_id)
       and b.deleted_at is null
       and b.chan_ota
       and b.status in ('giu_cho', 'da_coc', 'dang_o')
       and b.end_date >= v_homnay
  ), '[]'::jsonb));
end $$;

revoke all on function public.ical_lich_ban(text) from public, anon, authenticated;
grant execute on function public.ical_lich_ban(text) to service_role;
