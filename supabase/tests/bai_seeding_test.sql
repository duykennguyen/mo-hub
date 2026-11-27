-- =====================================================================
-- KIỂM THỬ KHO BÀI SEEDING (migration 20261127000001). Tự hoàn tác.
-- =====================================================================
begin;
update public.app_settings set value = 'test-admin@mo.test' where key = 'admin_email';
insert into auth.users (id, email) values
  ('5e000000-0000-4000-8000-000000000001', 'test-admin@mo.test'),
  ('5e000000-0000-4000-8000-000000000002', 'test-ql@mo.test'),
  ('5e000000-0000-4000-8000-000000000003', 'test-nv@mo.test');
update profiles set status = 'approved', role = 'manager' where id = '5e000000-0000-4000-8000-000000000002';
update profiles set status = 'approved', role = 'staff'   where id = '5e000000-0000-4000-8000-000000000003';
insert into properties (id, code, name) values ('5e000000-0000-4000-8000-0000000000a1', 'TSD', 'Nhà test seeding');
insert into seeding_posts (property_id, goc, noi_dung) values ('5e000000-0000-4000-8000-0000000000a1', 'Thuê tháng', 'Bài mẫu');

-- 1. Người chưa đăng nhập: không thấy bài
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$ begin
  begin
    if exists (select 1 from seeding_posts) then raise exception 'FAIL 1: anon thấy bài seeding'; end if;
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- 2. Nhân viên: không thấy
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5e000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
do $$ begin
  if exists (select 1 from seeding_posts) then raise exception 'FAIL 2: nhân viên thấy bài seeding'; end if;
end $$;
reset role;

-- 3. Quản lý: thấy, đánh dấu đã đăng được, không thêm/xóa được
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5e000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
update seeding_posts set so_lan_dang = so_lan_dang + 1, dang_lan_cuoi = now() where goc = 'Thuê tháng';
delete from seeding_posts;
do $$ begin
  begin update seeding_posts set deleted_at = now();
  exception when insufficient_privilege then null; end;
end $$;
do $$
declare ok boolean := false;
begin
  if (select so_lan_dang from seeding_posts where goc = 'Thuê tháng') <> 1 then raise exception 'FAIL 3a: quản lý không đánh dấu đã đăng được'; end if;
  begin insert into seeding_posts (property_id, goc, noi_dung) values ('5e000000-0000-4000-8000-0000000000a1', 'x', 'x');
  exception when insufficient_privilege then ok := true; end;
  if not ok then raise exception 'FAIL 3b: quản lý thêm được bài'; end if;
end $$;
reset role;
do $$ begin
  if not exists (select 1 from seeding_posts where goc = 'Thuê tháng' and deleted_at is null) then raise exception 'FAIL 3c: quản lý xóa được bài'; end if;
end $$;

-- 4. Quản trị: thêm, xóa được
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"5e000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
insert into seeding_posts (property_id, goc, noi_dung) values ('5e000000-0000-4000-8000-0000000000a1', 'Tiếng Anh', 'Sample');
update seeding_posts set deleted_at = now() where goc = 'Thuê tháng';
do $$ begin
  if (select count(*) from seeding_posts where property_id = '5e000000-0000-4000-8000-0000000000a1' and deleted_at is null) <> 1 then
    raise exception 'FAIL 4: quản trị thêm/xóa không đúng'; end if;
end $$;
reset role;

select 'bai_seeding_test: QUA' as ket_qua;
rollback;
