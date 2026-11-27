-- Kho bài seeding: thêm bản tiếng Anh cho từng bài (đăng hội nhóm expat / khách quốc tế).
-- Quyền giữ nguyên như bảng seeding_posts (xem + sửa: admin, quản lý).
alter table public.seeding_posts add column noi_dung_en text;
