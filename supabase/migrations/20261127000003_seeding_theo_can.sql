-- Kho bài seeding: gắn bài với từng căn (CamF có 6 căn, mỗi căn bộ bài riêng).
-- Để trống = bài chung cho cả nhà.
alter table public.seeding_posts add column unit_id uuid references public.units(id) on delete set null;
create index seeding_posts_can on public.seeding_posts (unit_id);

-- Cho phép máy chủ (lệnh quản trị chạy bằng quyền postgres/service_role) xóa mềm bài, ngoài admin.
create or replace function public.seeding_posts_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.deleted_at is distinct from old.deleted_at and not (is_admin() or la_may_chu()) then
    raise exception 'Chỉ quản trị viên được xóa bài seeding' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $$;
