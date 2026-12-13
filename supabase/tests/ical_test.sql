-- =====================================================================
-- KIỂM THỬ LINK ICAL THEO CĂN (migration 20261203000001)
-- Dán toàn bộ vào Supabase > SQL Editor > Run. Không lỗi đỏ = QUA. Tự hoàn tác.
-- =====================================================================
begin;

-- 0. Migration đã tạo sẵn link cho mọi căn đang khai thác
do $$ begin
  if exists (select 1 from units u where u.active and not exists (select 1 from ical_tokens t where t.unit_id = u.id)) then
    raise exception 'FAIL 0: còn căn đang khai thác chưa có link iCal'; end if;
end $$;

update public.app_settings set value = 'test-admin@mo.test' where key = 'admin_email';
insert into auth.users (id, email) values
  ('ee000000-0000-4000-8000-000000000001', 'test-admin@mo.test'),
  ('ee000000-0000-4000-8000-000000000002', 'test-ql@mo.test'),
  ('ee000000-0000-4000-8000-000000000003', 'test-xem@mo.test');
update profiles set status = 'approved', role = 'manager' where id = 'ee000000-0000-4000-8000-000000000002';
update profiles set status = 'approved', role = 'viewer'  where id = 'ee000000-0000-4000-8000-000000000003';

-- Dữ liệu giả: 1 nhà, 2 căn, 1 khách có đủ dữ liệu cá nhân
insert into properties (id, code, name) values ('ee000000-0000-4000-8000-0000000000a1', 'TIC', 'Nhà test iCal');
insert into units (id, property_id, code, name) values
  ('ee000000-0000-4000-8000-0000000000b1', 'ee000000-0000-4000-8000-0000000000a1', 'U1', 'Căn một'),
  ('ee000000-0000-4000-8000-0000000000b2', 'ee000000-0000-4000-8000-0000000000a1', 'U2', 'Căn hai');
insert into guests (id, full_name, phone, email, note) values
  ('ee000000-0000-4000-8000-0000000000c1', 'Khách Bí Mật', '0905999888', 'bimat@example.com', 'ghi chú kín');

-- Ngày tính theo giờ VN, tương đối với hôm nay. Căn một:
--   dang_o    hôm nay-3 → +2   (có)        giu_cho  +10 → +12  (có)
--   da_coc    +20 → +50        (có)        huy      +12 → +15  (không)
--   ket_thuc  -30 → -20        (không)     đã xóa   +60 → +65  (không)
--   da_coc đã trả phòng trước hôm nay -15 → -10 (không)
-- Căn hai: da_coc +10 → +12 (không được lọt sang link của căn một)
create temp table d as select (now() at time zone 'Asia/Ho_Chi_Minh')::date as h;
create temp table tk (lan int, token text);
grant select on d to authenticated, service_role;
grant all on tk to authenticated, service_role;
insert into bookings (unit_id, guest_id, start_date, end_date, status, channel, rent_amount, deposit_amount, broker_name, note, deleted_at)
select 'ee000000-0000-4000-8000-0000000000b1'::uuid, 'ee000000-0000-4000-8000-0000000000c1'::uuid,
       h + a, h + b, s::booking_status, 'airbnb', 12345678, 7654321, 'Môi Giới Hoa', 'ghi chú kín', x
  from d, (values (-3, 2, 'dang_o', null::timestamptz), (10, 12, 'giu_cho', null), (20, 50, 'da_coc', null),
                  (12, 15, 'huy', null), (-30, -20, 'ket_thuc', null), (60, 65, 'da_coc', now()),
                  (-15, -10, 'da_coc', null)) v(a, b, s, x);
insert into bookings (unit_id, start_date, end_date, status)
select 'ee000000-0000-4000-8000-0000000000b2', h + 10, h + 12, 'da_coc' from d;

-- 1. Khách (khóa publishable): không đọc bảng, không gọi được hàm nào
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
declare ok boolean;
begin
  ok := false; begin perform 1 from ical_tokens; exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 1a: anon đọc được ical_tokens'; end if;
  ok := false; begin perform tao_lai_token_ical('ee000000-0000-4000-8000-0000000000b1'); exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 1b: anon gọi được tao_lai_token_ical'; end if;
  ok := false; begin perform ical_lich_ban(repeat('a', 64)); exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 1c: anon gọi được ical_lich_ban'; end if;
end $$;
reset role;

-- 2. Quản lý và chủ đầu tư: không thấy token, không tạo/đổi được, không ghi thẳng bảng
do $$
declare
  nguoi uuid;
  ok boolean;
begin
  foreach nguoi in array array['ee000000-0000-4000-8000-000000000002', 'ee000000-0000-4000-8000-000000000003']::uuid[] loop
    perform set_config('request.jwt.claims', json_build_object('sub', nguoi, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if exists (select 1 from ical_tokens) then raise exception 'FAIL 2a: % thấy token', nguoi; end if;
    ok := false; begin perform tao_lai_token_ical('ee000000-0000-4000-8000-0000000000b1'); exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'FAIL 2b: % tạo được token', nguoi; end if;
    ok := false; begin insert into ical_tokens (unit_id, token) values ('ee000000-0000-4000-8000-0000000000b2', repeat('c', 64));
    exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'FAIL 2c: % ghi thẳng được ical_tokens', nguoi; end if;
    ok := false; begin perform ical_lich_ban(repeat('a', 64)); exception when insufficient_privilege then ok := true; end;
    if not ok then raise exception 'FAIL 2d: % gọi được ical_lich_ban', nguoi; end if;
    reset role;
  end loop;
end $$;

-- 3. Admin: tạo và đổi link được, xem được token; vẫn không gọi ical_lich_ban, không sửa tay token
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ee000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
insert into tk select 1, tao_lai_token_ical('ee000000-0000-4000-8000-0000000000b1');
insert into tk select 2, tao_lai_token_ical('ee000000-0000-4000-8000-0000000000b1');
insert into tk select 3, tao_lai_token_ical('ee000000-0000-4000-8000-0000000000b2');
do $$
declare ok boolean;
begin
  if exists (select 1 from tk where token !~ '^[0-9a-f]{64}$') then raise exception 'FAIL 3a: token sai dạng'; end if;
  if (select token from tk where lan = 1) = (select token from tk where lan = 2) then raise exception 'FAIL 3b: tạo lại mà token không đổi'; end if;
  if (select token from ical_tokens where unit_id = 'ee000000-0000-4000-8000-0000000000b1') <> (select token from tk where lan = 2) then
    raise exception 'FAIL 3c: admin không đọc được token mới'; end if;
  if (select created_by from ical_tokens where unit_id = 'ee000000-0000-4000-8000-0000000000b1') is null then
    raise exception 'FAIL 3d: không ghi người tạo'; end if;
  ok := false; begin perform ical_lich_ban((select token from tk where lan = 2)); exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 3e: admin gọi thẳng được ical_lich_ban (chỉ máy chủ)'; end if;
  ok := false; begin update ical_tokens set token = repeat('d', 64) where unit_id = 'ee000000-0000-4000-8000-0000000000b1';
  exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 3f: admin sửa tay được token'; end if;
  ok := false; begin perform tao_lai_token_ical('ee000000-0000-4000-8000-0000000000ff'); exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 3g: tạo token cho căn không tồn tại'; end if;
end $$;
reset role;

-- 4. Máy chủ (service role, như Edge Function): đúng ngày bận, đúng căn, không lộ dữ liệu khách
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$
declare
  moi  text := (select token from tk where lan = 2);
  cu   text := (select token from tk where lan = 1);
  hn   date := (select h from d);
  kq   jsonb;
  ds   jsonb;
  chu  text;
  lo   text;
begin
  kq := ical_lich_ban(moi);
  ds := kq -> 'su_kien';
  if jsonb_array_length(ds) <> 3 then raise exception 'FAIL 4a: phải có đúng 3 khoảng bận, được %', ds; end if;
  if (ds -> 0 ->> 'tu')::date <> hn - 3  or (ds -> 0 ->> 'den')::date <> hn + 2
  or (ds -> 1 ->> 'tu')::date <> hn + 10 or (ds -> 1 ->> 'den')::date <> hn + 12
  or (ds -> 2 ->> 'tu')::date <> hn + 20 or (ds -> 2 ->> 'den')::date <> hn + 50 then
    raise exception 'FAIL 4b: sai ngày (phải là ngày nhận → ngày trả phòng): %', ds; end if;
  if exists (select 1 from jsonb_array_elements(ds) e where e ->> 'trang_thai' not in ('giu_cho', 'da_coc', 'dang_o')) then
    raise exception 'FAIL 4c: lọt booking hủy/kết thúc: %', ds; end if;
  if exists (select 1 from jsonb_array_elements(ds) e
              where (select array_agg(k order by k) from jsonb_object_keys(e) k) <> array['den', 'trang_thai', 'tu', 'uid']) then
    raise exception 'FAIL 4d: có trường ngoài uid/tu/den/trang_thai: %', ds; end if;
  if (select count(distinct e ->> 'uid') from jsonb_array_elements(ds) e where e ->> 'uid' ~ '^[0-9a-f]{32}$') <> 3 then
    raise exception 'FAIL 4e: uid phải là 32 ký tự hex, khác nhau: %', ds; end if;
  if ical_lich_ban(moi) <> kq then raise exception 'FAIL 4f: gọi lại ra kết quả khác (uid không ổn định)'; end if;

  chu := kq::text;
  foreach lo in array array['Bí Mật', '0905999888', 'bimat@', 'ghi chú kín', '12345678', '7654321', 'airbnb', 'Hoa',
                            'ee000000', 'Căn một', 'TIC'] loop
    if position(lo in chu) > 0 then raise exception 'FAIL 4g: lộ "%" trong %', lo, chu; end if;
  end loop;

  -- Token cũ (đã đổi), token lạ, rỗng, null → null (function trả 404)
  if ical_lich_ban(cu) is not null then raise exception 'FAIL 4h: token cũ vẫn chạy sau khi đổi'; end if;
  if ical_lich_ban(repeat('0', 64)) is not null or ical_lich_ban('') is not null or ical_lich_ban(null) is not null then
    raise exception 'FAIL 4i: token sai vẫn trả lịch'; end if;

  -- Căn hai chỉ thấy lịch của căn hai
  ds := ical_lich_ban((select token from tk where lan = 3)) -> 'su_kien';
  if jsonb_array_length(ds) <> 1 or (ds -> 0 ->> 'tu')::date <> hn + 10 then
    raise exception 'FAIL 4j: lịch căn hai sai: %', ds; end if;
end $$;
reset role;

-- 5. Hủy booking thì ngày đó trống lại ngay trên link
update bookings set status = 'huy'
 where unit_id = 'ee000000-0000-4000-8000-0000000000b1' and status = 'giu_cho';
do $$ begin
  if jsonb_array_length(ical_lich_ban((select token from tk where lan = 2)) -> 'su_kien') <> 2 then
    raise exception 'FAIL 5: hủy rồi mà vẫn còn trên lịch'; end if;
end $$;

-- 6. Booking "không chặn Airbnb" (chan_ota = false, migration 20261213000002):
--    rời khỏi link iCal, nhưng vẫn chống trùng trên lịch Mô; bật lại thì quay lại link
do $$ begin
  if exists (select 1 from bookings where chan_ota is distinct from true) then
    raise exception 'FAIL 6a: booking mặc định phải chan_ota = true'; end if;
end $$;
update bookings set chan_ota = false
 where unit_id = 'ee000000-0000-4000-8000-0000000000b1' and status = 'dang_o';

set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$
declare ds jsonb := ical_lich_ban((select token from tk where lan = 2)) -> 'su_kien';
begin
  if jsonb_array_length(ds) <> 1 or ds -> 0 ->> 'trang_thai' <> 'da_coc' then
    raise exception 'FAIL 6b: booking không chặn Airbnb vẫn lên link: %', ds; end if;
end $$;
reset role;

do $$
declare ok boolean := false;
begin
  begin
    insert into bookings (unit_id, start_date, end_date, term_type, status)
    select unit_id, start_date, end_date, 'ngan_han', 'giu_cho' from bookings
     where unit_id = 'ee000000-0000-4000-8000-0000000000b1' and status = 'dang_o';
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 6c: booking không chặn Airbnb mà lịch Mô cho đặt trùng'; end if;
end $$;
update bookings set chan_ota = true
 where unit_id = 'ee000000-0000-4000-8000-0000000000b1' and status = 'dang_o';

set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$ begin
  if jsonb_array_length(ical_lich_ban((select token from tk where lan = 2)) -> 'su_kien') <> 2 then
    raise exception 'FAIL 6d: bật chặn lại mà không quay lại link'; end if;
end $$;
reset role;

select 'ical_test: QUA' as ket_qua;
rollback;
