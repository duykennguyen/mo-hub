-- =====================================================================
-- KIỂM THỬ PHÒNG NẰM TRONG CĂN — khóa lịch chéo (migration 20261213000001)
-- Như Lá É, Húng Quế nằm trong Thơm: căn chứa có khách thì khóa các phòng,
-- phòng có khách thì khóa căn chứa, các phòng KHÔNG khóa nhau.
-- Dán toàn bộ vào Supabase > SQL Editor > Run. Không lỗi đỏ = QUA. Tự hoàn tác.
-- =====================================================================
begin;

update public.app_settings set value = 'test-admin-ptc@mo.test' where key = 'admin_email';
insert into auth.users (id, email) values ('dd000000-0000-4000-8000-000000000001', 'test-admin-ptc@mo.test');

-- Nhà test: căn chứa P, 2 phòng A và B nằm trong P, căn độc lập X. Nhà khác N2.
insert into properties (id, code, name) values
  ('dd000000-0000-4000-8000-0000000000a1', 'TPTC', 'Nhà test phòng trong căn'),
  ('dd000000-0000-4000-8000-0000000000a2', 'TPTC2', 'Nhà test khác');
insert into units (id, property_id, code, name, parent_unit_id) values
  ('dd000000-0000-4000-8000-0000000000b0', 'dd000000-0000-4000-8000-0000000000a1', 'P', 'Căn chứa', null),
  ('dd000000-0000-4000-8000-0000000000b1', 'dd000000-0000-4000-8000-0000000000a1', 'A', 'Phòng A', 'dd000000-0000-4000-8000-0000000000b0'),
  ('dd000000-0000-4000-8000-0000000000b2', 'dd000000-0000-4000-8000-0000000000a1', 'B', 'Phòng B', 'dd000000-0000-4000-8000-0000000000b0'),
  ('dd000000-0000-4000-8000-0000000000b3', 'dd000000-0000-4000-8000-0000000000a1', 'X', 'Căn độc lập', null),
  ('dd000000-0000-4000-8000-0000000000b4', 'dd000000-0000-4000-8000-0000000000a1', 'Y', 'Căn Y', null);

create temp table d as select (now() at time zone 'Asia/Ho_Chi_Minh')::date as h;
grant select on d to authenticated, service_role;

-- ---------------------------------------------------------------------
-- 1. Cấu trúc: cùng nhà, một tầng, không tự trỏ vào mình
-- ---------------------------------------------------------------------
do $$
declare ok boolean;
begin
  ok := false; begin
    insert into units (property_id, code, name, parent_unit_id)
    values ('dd000000-0000-4000-8000-0000000000a1', 'A2', 'Phòng trong phòng', 'dd000000-0000-4000-8000-0000000000b1');
  exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 1a: tạo được phòng nằm trong một phòng khác (2 tầng)'; end if;

  ok := false; begin
    insert into units (property_id, code, name, parent_unit_id)
    values ('dd000000-0000-4000-8000-0000000000a2', 'Z', 'Phòng khác nhà', 'dd000000-0000-4000-8000-0000000000b0');
  exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 1b: phòng nằm được trong căn của nhà khác'; end if;

  ok := false; begin
    update units set parent_unit_id = id where id = 'dd000000-0000-4000-8000-0000000000b3';
  exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 1c: căn nằm được trong chính nó'; end if;

  ok := false; begin
    update units set parent_unit_id = 'dd000000-0000-4000-8000-0000000000b3' where id = 'dd000000-0000-4000-8000-0000000000b0';
  exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 1d: căn đang chứa phòng lại nằm được trong căn khác'; end if;

  ok := false; begin
    update units set property_id = 'dd000000-0000-4000-8000-0000000000a2' where id = 'dd000000-0000-4000-8000-0000000000b0';
  exception when others then ok := true; end;
  if not ok then raise exception 'FAIL 1e: căn đang chứa phòng chuyển được sang nhà khác'; end if;
end $$;

-- ---------------------------------------------------------------------
-- 2. Khóa chéo khi đặt, đổi ngày, đổi căn, khôi phục
-- ---------------------------------------------------------------------
insert into bookings (unit_id, start_date, end_date, status)
select 'dd000000-0000-4000-8000-0000000000b0', h + 10, h + 15, 'da_coc' from d;      -- P [10,15)
insert into bookings (unit_id, start_date, end_date, status)
select 'dd000000-0000-4000-8000-0000000000b3', h + 100, h + 101, 'da_coc' from d;    -- X [100,101)

do $$
declare
  h date := (select h from d);
  ok boolean;
  loi text;
  v_id bigint;
begin
  -- 2a. Căn chứa có khách → phòng A bị khóa, lời báo nêu rõ căn nào và vì sao
  ok := false; begin
    insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b1', h + 12, h + 14, 'giu_cho');
  exception when exclusion_violation then ok := true; loi := sqlerrm; end;
  if not ok then raise exception 'FAIL 2a: đặt được phòng A khi căn chứa đã có khách'; end if;
  if loi not like 'Trùng lịch: Căn chứa đã có khách%(Phòng A nằm trong Căn chứa).' then
    raise exception 'FAIL 2a: lời báo chưa rõ: %', loi; end if;

  -- 2b. … và phòng B cũng bị khóa
  ok := false; begin
    insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b2', h + 14, h + 16, 'da_coc');
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2b: đặt được phòng B khi căn chứa đã có khách'; end if;

  -- 2c. Nối đuôi được: trả phòng sáng, nhận phòng chiều cùng ngày
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b1', h + 15, h + 18, 'da_coc');
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b1', h + 5, h + 10, 'da_coc');

  -- 2d. Hai phòng cùng căn KHÔNG khóa nhau
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b1', h + 20, h + 25, 'giu_cho');
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b2', h + 20, h + 25, 'giu_cho');

  -- 2e. Phòng có khách → căn chứa bị khóa
  ok := false; begin
    insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b0', h + 22, h + 23, 'giu_cho');
  exception when exclusion_violation then ok := true; loi := sqlerrm; end;
  if not ok then raise exception 'FAIL 2e: đặt được căn chứa khi phòng đã có khách'; end if;
  if loi not like 'Trùng lịch: Phòng A đã có khách%(Phòng A nằm trong Căn chứa).' then
    raise exception 'FAIL 2e: lời báo chưa rõ: %', loi; end if;

  -- 2f. Hủy phòng A thì căn chứa vẫn khóa vì phòng B; xóa nốt B thì đặt được
  update bookings set status = 'huy' where unit_id = 'dd000000-0000-4000-8000-0000000000b1' and start_date = h + 20;
  ok := false; begin
    insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b0', h + 22, h + 23, 'giu_cho');
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2f: căn chứa không bị khóa dù phòng B còn khách'; end if;
  update bookings set deleted_at = now() where unit_id = 'dd000000-0000-4000-8000-0000000000b2' and start_date = h + 20;
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b0', h + 22, h + 23, 'giu_cho');

  -- 2g. Khôi phục booking đã xóa mà nay trùng → bị chặn
  ok := false; begin
    update bookings set deleted_at = null where unit_id = 'dd000000-0000-4000-8000-0000000000b2' and start_date = h + 20;
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2g: khôi phục được booking phòng B trùng căn chứa'; end if;

  -- 2h. Booking đã hủy không chặn ai; mở lại (đổi trạng thái) mà trùng → bị chặn
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b2', h + 11, h + 13, 'huy')
    returning id into v_id;
  ok := false; begin
    update bookings set status = 'giu_cho' where id = v_id;
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2h: mở lại được booking đã hủy trùng căn chứa'; end if;

  -- 2i. Chuyển booking của căn độc lập sang phòng A vào ngày căn chứa có khách → bị chặn
  ok := false; begin
    update bookings set unit_id = 'dd000000-0000-4000-8000-0000000000b1', start_date = h + 11, end_date = h + 12
     where unit_id = 'dd000000-0000-4000-8000-0000000000b3' and start_date = h + 100;
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2i: chuyển được booking sang phòng A trùng căn chứa'; end if;

  -- 2j. Gia hạn căn chứa lấn sang ngày phòng A có khách → bị chặn
  ok := false; begin
    update bookings set end_date = h + 16 where unit_id = 'dd000000-0000-4000-8000-0000000000b0' and start_date = h + 10;
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2j: gia hạn được căn chứa lấn vào ngày phòng A'; end if;

  -- 2k. Trùng trong cùng một căn vẫn bị ràng buộc cũ chặn
  ok := false; begin
    insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b1', h + 16, h + 17, 'giu_cho');
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2k: trùng lịch trong cùng phòng A không bị chặn'; end if;

  -- 2l. Căn độc lập không bị ảnh hưởng
  insert into bookings (unit_id, start_date, end_date, status) values ('dd000000-0000-4000-8000-0000000000b3', h + 10, h + 15, 'giu_cho');
end $$;

-- 2m. Người đăng nhập (admin, đi qua RLS) cũng bị chặn y hệt
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"dd000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
do $$
declare ok boolean := false;
begin
  if not is_admin() then raise exception 'FAIL 2m: dựng tài khoản admin test chưa đúng'; end if;
  begin
    insert into bookings (unit_id, start_date, end_date, status)
    select 'dd000000-0000-4000-8000-0000000000b2', h + 11, h + 12, 'giu_cho' from d;
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2m: admin đặt được phòng B khi căn chứa đã có khách'; end if;
end $$;
reset role;

-- ---------------------------------------------------------------------
-- 3. Nối phòng vào căn khi lịch đang chồng nhau → báo ngay
-- ---------------------------------------------------------------------
insert into bookings (unit_id, start_date, end_date, status)
select 'dd000000-0000-4000-8000-0000000000b4', h + 11, h + 13, 'da_coc' from d;      -- Y [11,13) chồng P [10,15)
do $$
declare ok boolean := false;
begin
  begin
    update units set parent_unit_id = 'dd000000-0000-4000-8000-0000000000b0' where id = 'dd000000-0000-4000-8000-0000000000b4';
  exception when exclusion_violation then ok := true; end;
  if not ok then raise exception 'FAIL 3: nối được căn Y vào căn chứa dù lịch đang chồng'; end if;
end $$;

-- ---------------------------------------------------------------------
-- 4. Báo cáo sáng: căn bị khóa không tính là còn trống
-- ---------------------------------------------------------------------
do $$
declare
  h date := (select h from d);
  trong jsonb;
begin
  -- ngày +12: căn chứa có khách → cả A và B đều không trống
  trong := bao_cao_ngay(h + 12) -> 'con_trong';
  if trong ? 'Căn chứa' or trong ? 'Phòng A' or trong ? 'Phòng B' then
    raise exception 'FAIL 4a: ngày căn chứa có khách mà báo cáo vẫn ghi trống: %', trong; end if;

  -- ngày +16: chỉ phòng A có khách → căn chứa khóa, phòng B vẫn trống
  trong := bao_cao_ngay(h + 16) -> 'con_trong';
  if trong ? 'Căn chứa' or trong ? 'Phòng A' then
    raise exception 'FAIL 4b: phòng A có khách mà căn chứa / phòng A vẫn ghi trống: %', trong; end if;
  if not trong ? 'Phòng B' then raise exception 'FAIL 4b: phòng B bị khóa oan vì phòng A có khách'; end if;
  if not trong ? 'Căn độc lập' then raise exception 'FAIL 4b: căn không liên quan bị mất khỏi danh sách trống'; end if;
end $$;

-- ---------------------------------------------------------------------
-- 5. Link iCal: căn chứa xuất cả ngày của 2 phòng; mỗi phòng xuất ngày của căn chứa,
--    không xuất ngày của phòng kia; vẫn không có dữ liệu khách
-- ---------------------------------------------------------------------
insert into ical_tokens (unit_id, token) values
  ('dd000000-0000-4000-8000-0000000000b0', repeat('1', 64)),
  ('dd000000-0000-4000-8000-0000000000b1', repeat('2', 64)),
  ('dd000000-0000-4000-8000-0000000000b2', repeat('3', 64))
on conflict (unit_id) do update set token = excluded.token;

-- Trạng thái cuối (ngày tính từ hôm nay), chỉ đếm booking còn chiếm chỗ:
--   P: [10,15) [22,23)     A: [5,10) [15,18)     B: không còn booking nào chiếm chỗ
do $$
declare
  h date := (select h from d);
  ds jsonb;
  tu date[];
begin
  ds := ical_lich_ban(repeat('1', 64)) -> 'su_kien';
  select array_agg((e->>'tu')::date order by (e->>'tu')::date) into tu from jsonb_array_elements(ds) e;
  if tu is distinct from array[h + 5, h + 10, h + 15, h + 22] then
    raise exception 'FAIL 5a: link căn chứa phải có ngày của căn chứa + các phòng, có: %', tu; end if;

  ds := ical_lich_ban(repeat('2', 64)) -> 'su_kien';
  select array_agg((e->>'tu')::date order by (e->>'tu')::date) into tu from jsonb_array_elements(ds) e;
  if tu is distinct from array[h + 5, h + 10, h + 15, h + 22] then
    raise exception 'FAIL 5b: link phòng A phải có ngày của phòng A + căn chứa, có: %', tu; end if;

  ds := ical_lich_ban(repeat('3', 64)) -> 'su_kien';
  select array_agg((e->>'tu')::date order by (e->>'tu')::date) into tu from jsonb_array_elements(ds) e;
  if tu is distinct from array[h + 10, h + 22] then
    raise exception 'FAIL 5c: link phòng B phải có ngày của căn chứa, không có ngày của phòng A; có: %', tu; end if;

  if exists (select 1 from jsonb_array_elements(ical_lich_ban(repeat('1', 64)) -> 'su_kien') e
              where (select array_agg(k order by k) from jsonb_object_keys(e) k) <> array['den', 'trang_thai', 'tu', 'uid']) then
    raise exception 'FAIL 5d: sự kiện iCal có thêm trường ngoài uid/tu/den/trang_thai'; end if;
  if (select count(distinct e->>'uid') from jsonb_array_elements(ical_lich_ban(repeat('1', 64)) -> 'su_kien') e) <> 4 then
    raise exception 'FAIL 5e: uid trong link căn chứa bị trùng'; end if;
end $$;

-- ---------------------------------------------------------------------
-- 6. View căn công khai có cột căn chứa (để lịch vẽ ngày khóa khi mở lại lịch công khai)
-- ---------------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$ begin
  perform parent_unit_id from public_units limit 1;
end $$;
reset role;

select 'Kiểm thử phòng nằm trong căn đã qua' as ket_qua;
rollback;
