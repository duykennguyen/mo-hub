-- KIỂM THỬ HOA HỒNG THEO % (migration 20261220000001). Không lỗi đỏ = QUA. Tự hoàn tác.
begin;
insert into properties (id, code, name) values ('ef000000-0000-4000-8000-0000000000a1', 'THH', 'Nhà test hoa hồng');
insert into units (id, property_id, code, name) values
  ('ef000000-0000-4000-8000-0000000000b1', 'ef000000-0000-4000-8000-0000000000a1', 'U1', 'Căn một');
do $$
declare v numeric; ok boolean := false;
begin
  insert into bookings (unit_id, start_date, end_date, commission_percent, commission_amount)
  values ('ef000000-0000-4000-8000-0000000000b1', '2031-01-01', '2031-01-05', 7.5, 750000)
  returning commission_percent into v;
  if v <> 7.5 then raise exception 'FAIL 1: không giữ được phần lẻ của %%'; end if;
  begin
    update bookings set commission_percent = 101 where unit_id = 'ef000000-0000-4000-8000-0000000000b1';
  exception when check_violation then ok := true; end;
  if not ok then raise exception 'FAIL 2: nhận mức hoa hồng trên 100%%'; end if;
  if exists (select 1 from information_schema.columns
              where table_name = 'bookings_viewer' and column_name = 'commission_percent') then
    raise exception 'FAIL 3: người chỉ xem thấy mức hoa hồng'; end if;
end $$;
rollback;
