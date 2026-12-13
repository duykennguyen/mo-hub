-- =====================================================================
-- PHÒNG NẰM TRONG CĂN — khóa lịch chéo
--
-- Chủ dự án 13/12/2026: Lá É và Húng Quế là 2 phòng ngủ nằm trong penthouse
-- Thơm (CamF), cho thuê riêng từng phòng trên Airbnb.
--   · Thơm có khách               → khóa cả Lá É và Húng Quế.
--   · Lá É hoặc Húng Quế có khách → khóa Thơm.
--   · Lá É và Húng Quế KHÔNG khóa nhau: hai khách ở hai phòng cùng lúc được.
--
-- Ghi bằng units.parent_unit_id (phòng → căn chứa nó), chỉ một tầng.
-- Chặn ở database (quyết định D6), không chỉ ở giao diện: trigger trên bookings
-- trả mã lỗi 23P01 giống ràng buộc trùng lịch cũ, nên web và bot đã bắt sẵn.
-- Ràng buộc cũ bookings_khong_trung_lich vẫn giữ cho trùng lịch trong cùng một căn.
--
-- Cùng sửa: báo cáo sáng (căn trống) và link iCal (Thơm xuất cả ngày bận của
-- 2 phòng, mỗi phòng xuất cả ngày bận của Thơm).
-- =====================================================================

alter table public.units
  add column parent_unit_id uuid references public.units(id) on delete restrict;
create index units_parent_unit_id_idx on public.units (parent_unit_id) where parent_unit_id is not null;
comment on column public.units.parent_unit_id is
  'Phòng nằm trong căn nào. Căn chứa có khách thì phòng khóa; phòng có khách thì căn chứa khóa; các phòng cùng căn không khóa nhau.';

-- ---------- Giữ cấu trúc đúng: cùng nhà, một tầng ----------
create or replace function public.kiem_phong_trong_can() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  cha    public.units%rowtype;
  v_hn   date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
begin
  if new.parent_unit_id is null then
    if tg_op = 'UPDATE' and new.property_id <> old.property_id
       and exists (select 1 from units where parent_unit_id = new.id) then
      raise exception 'Căn % đang chứa phòng, không chuyển sang nhà khác được', new.name;
    end if;
    return new;
  end if;

  if new.parent_unit_id = new.id then
    raise exception 'Căn không thể nằm trong chính nó';
  end if;
  select * into cha from units where id = new.parent_unit_id;
  if cha.property_id <> new.property_id then
    raise exception 'Phòng % phải cùng nhà với căn chứa nó (%)', new.name, cha.name;
  end if;
  if cha.parent_unit_id is not null then
    raise exception '% đã là phòng trong căn khác, không chứa thêm phòng được', cha.name;
  end if;
  if exists (select 1 from units where parent_unit_id = new.id) then
    raise exception '% đang chứa phòng khác, không nằm trong căn khác được', new.name;
  end if;
  -- Vừa nối mà lịch đang chồng nhau thì báo ngay, không để lịch mâu thuẫn
  if exists (
    select 1 from bookings a join bookings b on b.unit_id = cha.id
     where a.unit_id = new.id
       and a.deleted_at is null and a.status <> 'huy'
       and b.deleted_at is null and b.status <> 'huy'
       and a.end_date > v_hn and b.end_date > v_hn
       and a.start_date < b.end_date and b.start_date < a.end_date) then
    raise exception 'Lịch của % và % đang chồng nhau — sửa booking trước rồi mới nối phòng vào căn', new.name, cha.name
      using errcode = '23P01';
  end if;
  return new;
end $$;

create trigger units_phong_trong_can
  before insert or update of parent_unit_id, property_id on public.units
  for each row execute function public.kiem_phong_trong_can();

-- ---------- Chặn trùng lịch giữa căn chứa và phòng của nó ----------
-- security definer: phải thấy mọi booking liên quan, kể cả dòng RLS ẩn với người đang ghi.
-- Khóa advisory theo căn chứa: hai người đặt Thơm và Lá É cùng lúc thì người sau
-- chờ người trước xong rồi mới kiểm, không lọt cả hai.
create or replace function public.chan_trung_lich_can_lien_quan() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  u_nay  public.units%rowtype;
  r      record;
begin
  if new.status = 'huy' or new.deleted_at is not null then return new; end if;
  select * into u_nay from units where id = new.unit_id;
  if u_nay.parent_unit_id is null and not exists (select 1 from units where parent_unit_id = u_nay.id) then
    return new;                                   -- căn độc lập: chỉ ràng buộc cũ lo
  end if;

  perform pg_advisory_xact_lock(hashtextextended('mo-lich-can:' || coalesce(u_nay.parent_unit_id, u_nay.id)::text, 0));

  select b.start_date, b.end_date, uk.name as ten, (uk.id = u_nay.parent_unit_id) as la_can_chua
    into r
    from bookings b
    join units uk on uk.id = b.unit_id
   where b.id is distinct from new.id
     and b.deleted_at is null and b.status <> 'huy'
     and b.start_date < new.end_date and b.end_date > new.start_date
     and (uk.id = u_nay.parent_unit_id or uk.parent_unit_id = u_nay.id)
   order by b.start_date
   limit 1;

  if found then
    raise exception '%', format('Trùng lịch: %s đã có khách %s → %s%s.',
        r.ten, to_char(r.start_date, 'DD/MM/YYYY'), to_char(r.end_date, 'DD/MM/YYYY'),
        case when r.la_can_chua then format(' (%s nằm trong %s)', u_nay.name, r.ten)
             else format(' (%s nằm trong %s)', r.ten, u_nay.name) end)
      using errcode = '23P01';
  end if;
  return new;
end $$;

create trigger bookings_chan_trung_lich_can_lien_quan
  before insert or update of unit_id, start_date, end_date, status, deleted_at on public.bookings
  for each row execute function public.chan_trung_lich_can_lien_quan();

revoke all on function public.kiem_phong_trong_can() from public, anon, authenticated;
revoke all on function public.chan_trung_lich_can_lien_quan() from public, anon, authenticated;

-- ---------- View công khai: thêm cột căn chứa (đang khóa lịch, view căn vẫn mở) ----------
create or replace view public.public_units as
  select u.id, u.property_id, u.name, u.unit_type, u.bedrooms, u.max_guests,
         u.area_m2, u.sort, u.parent_unit_id
    from public.units u
    join public.properties p on p.id = u.property_id
   where u.is_published and u.active and p.is_published and p.active;

-- ---------- Báo cáo sáng: căn bị khóa vì căn liên quan có khách thì không tính là trống ----------
create or replace function public.bao_cao_ngay(p_ngay date default null)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_ngay date := coalesce(p_ngay, (now() at time zone 'Asia/Ho_Chi_Minh')::date);
  v_mai  date := v_ngay + 1;
  v_pii  boolean := la_may_chu() or can_book();   -- chủ đầu tư (viewer) không thuộc nhóm này
  v_kq   jsonb;
begin
  if not (la_may_chu() or can_view_booking()) then
    raise exception 'Bạn không có quyền xem báo cáo đặt phòng';
  end if;

  select jsonb_build_object(
    'ngay', v_ngay,
    'nhan_phong', coalesce((
      select jsonb_agg(d order by d->>'can')
      from (
        select jsonb_build_object(
          'id', b.id, 'can', u.name, 'nha', p.name,
          'khach', coalesce(g.full_name, '(chưa ghi tên)'),
          'sdt', case when v_pii then g.phone else null end,
          'den_ngay', b.end_date, 'kieu', b.term_type, 'trang_thai', b.status,
          'kenh', b.channel
        ) as d
        from bookings b
        join units u on u.id = b.unit_id
        join properties p on p.id = u.property_id
        left join guests g on g.id = b.guest_id
        where b.deleted_at is null and b.status <> 'huy' and b.start_date = v_ngay
      ) t), '[]'::jsonb),

    'tra_phong', coalesce((
      select jsonb_agg(d order by d->>'can')
      from (
        select jsonb_build_object(
          'id', b.id, 'can', u.name, 'nha', p.name,
          'khach', coalesce(g.full_name, '(chưa ghi tên)'),
          'tu_ngay', b.start_date, 'kieu', b.term_type,
          'coc', b.deposit_amount, 'trang_thai_coc', b.deposit_status
        ) as d
        from bookings b
        join units u on u.id = b.unit_id
        join properties p on p.id = u.property_id
        left join guests g on g.id = b.guest_id
        where b.deleted_at is null and b.status <> 'huy' and b.end_date = v_ngay
      ) t), '[]'::jsonb),

    'dang_o', coalesce((
      select jsonb_agg(d order by d->>'can')
      from (
        select jsonb_build_object(
          'id', b.id, 'can', u.name, 'nha', p.name,
          'khach', coalesce(g.full_name, '(chưa ghi tên)'),
          'den_ngay', b.end_date,
          'con_lai', (b.end_date - v_ngay)
        ) as d
        from bookings b
        join units u on u.id = b.unit_id
        join properties p on p.id = u.property_id
        left join guests g on g.id = b.guest_id
        where b.deleted_at is null and b.status <> 'huy'
          and b.start_date < v_ngay and b.end_date > v_ngay
      ) t), '[]'::jsonb),

    'mai_nhan', coalesce((
      select jsonb_agg(d order by d->>'can')
      from (
        select jsonb_build_object(
          'id', b.id, 'can', u.name, 'nha', p.name,
          'khach', coalesce(g.full_name, '(chưa ghi tên)'),
          'den_ngay', b.end_date, 'trang_thai', b.status
        ) as d
        from bookings b
        join units u on u.id = b.unit_id
        join properties p on p.id = u.property_id
        left join guests g on g.id = b.guest_id
        where b.deleted_at is null and b.status <> 'huy' and b.start_date = v_mai
      ) t), '[]'::jsonb),

    'con_trong', coalesce((
      select jsonb_agg(u.name order by u.name)
      from units u
      where u.active and not exists (
        select 1 from bookings b join units ub on ub.id = b.unit_id
        where (b.unit_id = u.id or ub.id = u.parent_unit_id or ub.parent_unit_id = u.id)
          and b.deleted_at is null and b.status <> 'huy'
          and b.start_date <= v_ngay and b.end_date > v_ngay)
    ), '[]'::jsonb),

    'qua_han', coalesce((
      select jsonb_build_object('so_khoan', count(*), 'tong', coalesce(sum(pm.amount_due - pm.amount_paid), 0))
      from payments pm join bookings b on b.id = pm.booking_id
      where b.deleted_at is null and pm.amount_paid < pm.amount_due and pm.due_date < v_ngay
    ), '{}'::jsonb),

    'sap_het_han', coalesce((
      select jsonb_agg(d order by d->>'den_ngay')
      from (
        select jsonb_build_object('can', u.name, 'khach', coalesce(g.full_name, '(chưa ghi tên)'),
                                  'den_ngay', b.end_date) as d
        from bookings b
        join units u on u.id = b.unit_id
        left join guests g on g.id = b.guest_id
        where b.deleted_at is null and b.status in ('da_coc', 'dang_o')
          and b.end_date > v_ngay and b.end_date <= v_ngay + 7
      ) t), '[]'::jsonb)
  ) into v_kq;

  return v_kq;
end $$;

revoke all on function public.bao_cao_ngay(date) from public, anon;
grant execute on function public.bao_cao_ngay(date) to authenticated, service_role;

-- ---------- iCal: mỗi link xuất cả ngày bận của căn liên quan ----------
-- Thơm: booking của Thơm + Lá É + Húng Quế. Lá É: booking của Lá É + Thơm (không có Húng Quế).
-- Vẫn chỉ 4 khóa uid/tu/den/trang_thai — không có tên căn, không có gì của khách.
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
       and b.status in ('giu_cho', 'da_coc', 'dang_o')
       and b.end_date >= v_homnay
  ), '[]'::jsonb));
end $$;

revoke all on function public.ical_lich_ban(text) from public, anon, authenticated;
grant execute on function public.ical_lich_ban(text) to service_role;

-- ---------- Dữ liệu: 2 phòng trong Thơm (chỉ chạy nếu database có căn Thơm của CamF) ----------
-- Giá, diện tích, số khách để trống: chủ dự án chưa chốt (không điền bằng suy đoán).
insert into public.units (property_id, code, name, unit_type, bedrooms, note, active, is_published, sort, parent_unit_id)
select t.property_id, v.code, v.name, 'phong', 1,
       'Phòng ngủ trong penthouse Thơm, cho thuê riêng. Thơm có khách thì phòng này khóa; phòng này có khách thì Thơm khóa; không khóa phòng còn lại.',
       true, t.is_published, v.sort, t.id
  from public.units t
  join public.properties p on p.id = t.property_id
 cross join (values ('LAE', 'Lá É', 7), ('HUNGQUE', 'Húng Quế', 8)) as v(code, name, sort)
 where p.code = 'CAMF' and t.code = 'THOM'
on conflict (property_id, code) do nothing;

-- Link iCal cho căn đang khai thác mà chưa có link
insert into public.ical_tokens (unit_id, token, created_by)
select id, encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex'), 'Hệ thống'
  from public.units where active
on conflict (unit_id) do nothing;
