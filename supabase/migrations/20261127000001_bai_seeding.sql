-- =====================================================================
-- KHO BÀI SEEDING THEO NHÀ (seeding.html): bài viết sẵn cho từng nhà để
-- chép và đăng tay lên các hội nhóm Facebook. Không tự đăng.
-- Xem: quản trị viên + quản lý (can_view_content). Đánh dấu "đã đăng": như trên.
-- Thêm / xóa mềm (deleted_at): chỉ quản trị viên — trigger chặn người khác đặt deleted_at (D7).
-- =====================================================================
create table public.seeding_posts (
  id           bigint generated always as identity primary key,
  property_id  uuid not null references public.properties(id) on delete cascade,
  goc          text not null,                 -- góc bài: "Thuê tháng", "Làm remote", "Tiếng Anh"…
  noi_dung     text not null,
  sort         int  not null default 0,
  so_lan_dang  int  not null default 0,
  dang_lan_cuoi timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz
);
create index seeding_posts_nha on public.seeding_posts (property_id, sort);

alter table public.seeding_posts enable row level security;
create policy "seeding_posts: xem" on public.seeding_posts for select using (can_view_content() and (deleted_at is null or is_admin()));
create policy "seeding_posts: sửa" on public.seeding_posts for update using (can_view_content()) with check (can_view_content());
create policy "seeding_posts: thêm" on public.seeding_posts for insert with check (is_admin());
-- Không có policy delete: không xóa cứng từ giao diện. Chỉ admin được đặt / bỏ deleted_at.
create or replace function public.seeding_posts_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.deleted_at is distinct from old.deleted_at and not is_admin() then
    raise exception 'Chỉ quản trị viên được xóa bài seeding' using errcode = '42501';
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger seeding_posts_guard before update on public.seeding_posts
  for each row execute function public.seeding_posts_guard();
